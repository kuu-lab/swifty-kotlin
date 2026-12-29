#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct InlineKIRPayloadWriterTests {
    @Test
    func writesExactBytesAndPreservesDuplicateOrderUnderBounds() throws {
        let root = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        var writer = InlineKIRPayloadWriter(directory: root, maxWorkers: 2, maxBytes: 8)
        try writer.append(name: "same.kirbin", content: "first")
        try writer.append(name: "other.kirbin", content: "abc")
        try writer.append(name: "same.kirbin", content: "last")
        try writer.append(name: "Case.kirbin", content: "old")
        try writer.append(name: "case.kirbin", content: "new")
        // A case-folded collision flushes the prior writer even on Linux.
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Case.kirbin").path))
        let large = "éééééé"
        try writer.append(name: "large.kirbin", content: large)
        // Over-budget single bodies are written immediately, not queued.
        #expect(try Data(contentsOf: root.appendingPathComponent("large.kirbin")) == Data(large.utf8))
        try writer.append(name: "empty.kirbin", content: "")
        try writer.finish()
        try writer.finish()
        for (name, content) in [("same.kirbin", "last"), ("other.kirbin", "abc"), ("case.kirbin", "new"), ("empty.kirbin", "")] {
            #expect(try Data(contentsOf: root.appendingPathComponent(name)) == Data(content.utf8))
        }
    }

    @Test
    func throwsEarliestPlannedWriteErrorAndStopsBeforeNextBatch() throws {
        let root = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["first.kirbin", "second.kirbin"] {
            // A directory at the payload path is a deterministic write error.
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        var writer = InlineKIRPayloadWriter(directory: root)
        try writer.append(name: "first.kirbin", content: "first")
        try writer.append(name: "second.kirbin", content: "second")
        do {
            try writer.append(name: "later.kirbin", content: "later")
            Issue.record("Expected a write failure")
        } catch {
            let nsError = error as NSError
            let path = nsError.userInfo[NSFilePathErrorKey] as? String
            let url = nsError.userInfo[NSURLErrorKey] as? URL
            #expect((path ?? url?.path)?.hasSuffix("first.kirbin") == true, "\(nsError)")
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("later.kirbin").path))
    }

    @Test(arguments: [0, 2])
    func nativeInlineArtifactWritesPreserveWholeTreeAndConsumer(optimization: Int) throws {
        let opt: OptimizationLevel = optimization == 0 ? .O0 : .O2
        try withTemporaryFile(contents: """
            inline fun inc(x: Int): Int = x + 1
            inline fun double(x: Int): Int = x * 2
            inline fun chain(x: Int): Int = inc(double(x))
            inline fun noArgs(): Int = 0
            """) { source in
            let root = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let consumer = root.appendingPathComponent("consumer.kt")
            try """
            fun main() { println(if (chain(20) + inc(0) + noArgs() == 42) "42" else "wrong") }
            """.write(to: consumer, atomically: true, encoding: .utf8)
            var trees: [[String: Data]] = []
            for mode in 0..<4 {
                var consumerInputs = [consumer.path]
                var searchPaths: [String] = []
                if mode < 3 {
                    let output = root.appendingPathComponent("lib-\(mode)").path
                    let options = CompilerOptions(
                        moduleName: "InlinePayloads", inputs: [source], outputPath: output, emit: .library,
                        target: .hostDefault(), optLevel: opt,
                        frontendFlags: ["jobs=2"] + (mode == 0 ? [] : ["inline-kir-parallel-writes"]),
                        includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    let ctx = makeBackendTestContext(options: options)
                    try runToLowering(ctx)
                    try CodegenPhase().run(ctx)
                    let library = URL(fileURLWithPath: output + ".kklib")
                    let enumerator = try #require(FileManager.default.enumerator(
                        at: library, includingPropertiesForKeys: [.isRegularFileKey]
                    ))
                    var files: [String: Data] = [:]
                    let rootPrefix = library.resolvingSymlinksInPath().path + "/"
                    for case let file as URL in enumerator {
                        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
                        let canonicalPath = file.resolvingSymlinksInPath().path
                        try #require(canonicalPath.hasPrefix(rootPrefix))
                        files[String(canonicalPath.dropFirst(rootPrefix.count))] = try Data(contentsOf: file)
                    }
                    let payloads = files.filter { $0.key.hasPrefix("inline-kir/") }.values
                    #expect(payloads.count == 4)
                    let zeroArgument = try #require(payloads.first { payload in
                        String(decoding: payload, as: UTF8.self).contains("\nparams=0\nparamSymbols=\n")
                    })
                    let text = String(decoding: zeroArgument, as: UTF8.self)
                    #expect(text.hasPrefix("version=2\n"))
                    #expect(text.contains("\nbody:\n"))
                    #expect(!text.hasSuffix("\n"))
                    trees.append(files)
                    searchPaths = [library.path]
                } else {
                    // Compare fresh artifact consumers with original source.
                    consumerInputs.insert(source, at: 0)
                }

                // Reuse the existing Klib inline execution console fixture;
                // do not build a whole stdlib just to print a control value.
                let sources = SourceManager()
                _ = sources.addFile(path: "__inline_payload_console.kt", contents: Data("""
                    package kotlin.io
                    @KsSymbolName("__kk_println_raw")
                    external fun println(message: String)
                    """.utf8), origin: .bundledStdlib)
                let consumerOptions = CompilerOptions(
                    moduleName: "InlinePayloadConsumer", inputs: consumerInputs,
                    outputPath: root.appendingPathComponent("run-\(mode)").path, emit: .executable,
                    searchPaths: searchPaths, target: .hostDefault(), optLevel: opt,
                    includeStdlib: false, allowDefaultStdlibLibrary: false
                )
                let user = CompilationContext(options: consumerOptions, sourceManager: sources,
                    diagnostics: DiagnosticEngine(), interner: StringInterner())
                try runToLowering(user)
                try CodegenPhase().run(user)
                try LinkPhase().run(user)
                let run = try CommandRunner.run(executable: user.options.outputPath, arguments: [])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "42")
            }
            #expect(trees[0] == trees[1])
            #expect(trees[1] == trees[2])
        }
    }
}
#endif
