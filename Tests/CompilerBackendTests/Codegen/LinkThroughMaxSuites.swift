@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkPhaseAutolinkStubReuseTests {
    @Test
    func testReusedLinkPhaseRecreatesStubAfterPreviousLinkRemovedItsDirectory() throws {
        let linuxTarget = TargetTriple(arch: "x86_64", vendor: "kswiftkstubtest", os: "linux-gnu", osVersion: nil)
        let linkPhase = LinkPhase()

        let firstStub = try #require(try linkPhase.emitSwiftAutolinkStubIfNeeded(target: linuxTarget))
        try FileManager.default.removeItem(atPath: URL(fileURLWithPath: firstStub).deletingLastPathComponent().path)

        let secondStub = try #require(try linkPhase.emitSwiftAutolinkStubIfNeeded(target: linuxTarget))
        defer {
            try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: secondStub).deletingLastPathComponent().path)
        }

        let contents = try String(contentsOfFile: secondStub, encoding: .utf8)
        #expect(contents.contains("_kswiftkRuntimeAutolinkAnchor"))
    }
}

#if os(macOS)
extension LinkPhaseIntegrationTests {
    @Test
    func linksAndRunsThroughClangWithCustomLibrariesAndQuotedOutputPath() throws {
        try withTemporaryFile(contents: "fun main() { println(42) }") { input in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let output = directory.appendingPathComponent("app with spaces").path
            let options = CompilerOptions(
                moduleName: "DirectClangLink", inputs: [input], outputPath: output,
                emit: .executable, libraryPaths: [directory.path], linkLibraries: ["sqlite3"],
                target: defaultTargetTriple()
            )
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            for _ in 0..<2 {
                timer.beginPhase("Link")
                try LinkPhase().run(ctx)
                timer.endPhase()
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.stdout == "42\n")
            }
            let second = try #require(timer.phaseRecords.last)
            #expect(second.subRecords.contains { $0.name == "Link/clang" })
            #expect(second.subRecords.contains { $0.name == "prelinkedObjects" })
            #expect(!second.subRecords.contains { $0.name == "Link/swiftc-plan" || $0.name == "Link/swiftc" })
        }
    }
}
#endif
