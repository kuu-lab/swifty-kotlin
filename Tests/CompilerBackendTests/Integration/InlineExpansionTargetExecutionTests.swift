@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

struct InlineExpansionTargetExecutionTests {
    @Test
    func expandsSameNamedOverloadsFromTwoFreshLibrariesAndTheModule() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let librarySources = [
            """
            package separateinline
            inline fun pick(value: Int): Int = value + 100
            """,
            """
            package separateinline
            inline fun pick(value: String): String = if (value == "first") "library first" else "library second"
            """,
        ]
        var libraries: [String] = []
        try withTemporaryFiles(contents: librarySources) { paths in
            for (path, module) in zip(paths, ["IntegerInline", "StringInline"]) {
                let output = directory.appendingPathComponent(module).path
                let context = CompilerTestSupport.makeCompilationContext(
                    inputs: [path], moduleName: module, emit: .library,
                    outputPath: output, includeStdlib: false
                )
                try runToLowering(context)
                try assertNoDiagnosticErrors(context)
                try emitNativeOutput(context)
                libraries.append(output + ".kklib")
            }
        }

        try withTemporaryFile(contents: """
        package separateinline
        inline fun pick(value: Boolean): String = if (value) "local true" else "local false"
        fun main() {
            writeResult(if (pick(7) == 107) "integer 7" else "wrong")
            writeResult(pick("first"))
            writeResult(pick(true))
            writeResult(if (pick(8) == 108) "integer 8" else "wrong")
            writeResult(pick("second"))
        }
        """) { path in
            let output = directory.appendingPathComponent("consumer").path
            let context = CompilerTestSupport.makeCompilationContext(
                inputs: [path], emit: .executable, outputPath: output,
                searchPaths: libraries, includeStdlib: false
            )
            _ = context.sourceManager.addFile(path: "__inline_target_console.kt", contents: Data("""
            package kotlin
            @KsSymbolName("__kk_println_raw")
            external fun writeResult(value: String)
            """.utf8), origin: .bundledStdlib)
            try runToLowering(context)
            try assertNoDiagnosticErrors(context)
            let sema = try #require(context.sema)
            let pick = context.interner.intern("pick")
            let targets = Set(sema.symbols.lookupAll(fqName: [context.interner.intern("separateinline"), pick]))
            #expect(targets.count == 3)
            let importedBodies = sema.importedInlineFunctions.functions.keys.filter(targets.contains)
            #expect(importedBodies.count == 2)
            let kir = try #require(context.kir)
            let main = try #require(findAllKIRFunctions(in: kir).first {
                $0.name == context.interner.intern("main")
            })
            #expect(!main.body.contains { instruction in
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { return false }
                return callee == pick || symbol.map(targets.contains) == true
            })
            try emitNativeOutput(context)
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "integer 7\nlibrary first\nlocal true\ninteger 8\nlibrary second\n")
        }
    }

    private func emitNativeOutput(_ context: CompilationContext) throws {
        do {
            try CodegenPhase().run(context)
            try LinkPhase().run(context)
        } catch {
            try assertNoDiagnosticErrors(context)
            throw error
        }
    }
}
