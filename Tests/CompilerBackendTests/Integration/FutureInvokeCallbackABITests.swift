@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct FutureInvokeCallbackABITests {
    @Test(arguments: [1, 2, 4])
    func callbacksUseRuntimeABI(jobs: Int) throws {
        let source = """
        fun forwarded(code: (Int) -> Int, value: Int): Int = invokeFuture(code, value)
        fun topLevelText(): String = "global"
        val globalText: () -> String = ::topLevelText

        fun main() {
            printResult(globalText())
            printResult(if (invokeFuture({ value: Int -> value + 1 }, 41) == 42) "direct" else "wrong")
            val offset = 7
            val code: (Int) -> Int = { it + offset }
            printResult(if (forwarded(code, 35) == 42) "captured" else "wrong")
            val anonymous: (Int) -> Int = fun(value: Int): Int { return value + 1 }
            printResult(if (forwarded(anonymous, 41) == 42) "anonymous" else "wrong")
            try {
                forwarded({ throw Throwable("callback") }, 1)
                printResult("missed")
            } catch (e: Throwable) {
                printResult("callback")
            }
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let sourceManager = SourceManager()
            _ = sourceManager.addFile(path: "__bundled_future_abi.kt", contents: Data("""
            package kotlin
            @KsSymbolName("kk_future_invoke")
            external fun <T, R> invokeFuture(code: (T) -> R, value: T): R
            @KsSymbolName("__kk_println_raw")
            external fun printResult(value: String)
            open class Throwable {
                @KsSymbolName("__kk_throwable_new")
                constructor(message: String?)
            }
            """.utf8), origin: .bundledStdlib)
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "FutureInvokeABI", inputs: [input], outputPath: output,
                emit: .executable, target: .hostDefault(),
                optLevel: jobs == 1 ? .O0 : .O2,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            ), sourceManager: sourceManager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToLowering(ctx)
            try assertNoDiagnosticErrors(ctx)
            do {
                if jobs == 1 {
                    try CodegenPhase().run(ctx)
                } else {
                    // Exercise the merged optimized object, not the separate-object path.
                    let bindings = try #require(LLVMCAPIBindings.loadUsable())
                    try #require(bindings.supportsBitcodeContextRemapping)
                    let emitter = NativeEmitter(
                        target: ctx.options.target, optLevel: .O2, debugInfo: false, bindings: bindings,
                        module: try #require(ctx.kir), interner: ctx.interner, moduleName: ctx.options.moduleName,
                        typeSystem: ctx.sema?.types, symbols: ctx.sema?.symbols, sourceManager: sourceManager,
                        parallelJobs: jobs
                    )
                    let objectPath = output + ".o"
                    defer { try? FileManager.default.removeItem(atPath: objectPath) }
                    try emitter.emitObject(outputPath: objectPath)
                    ctx.storeGeneratedObjectPath(objectPath)
                    try LinkPhase().run(ctx)
                }
            } catch {
                try assertNoDiagnosticErrors(ctx)
                throw error
            }
            try assertNoDiagnosticErrors(ctx)
            if jobs == 1 { try LinkPhase().run(ctx) }
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "global\ndirect\ncaptured\nanonymous\ncallback\n")
        }
    }

    @Test
    func sourceStdlibO2IRPassesLLVMVerification() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let verifier = try #require(bindings.verifyModuleFn)
        let source = try diffCaseSource("kclass_annotations_typed.kt", file: #filePath)
        try withTemporaryFile(contents: source) { input in
            let options = CompilerOptions(
                moduleName: "KUU1753", inputs: [input], outputPath: "unused",
                emit: .executable, target: .hostDefault(), optLevel: .O2,
                allowDefaultStdlibLibrary: false
            )
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try assertNoDiagnosticErrors(ctx)
            let emitter = NativeEmitter(
                target: options.target, optLevel: .O2, debugInfo: false,
                bindings: bindings, module: try #require(ctx.kir), interner: ctx.interner,
                moduleName: options.moduleName, typeSystem: ctx.sema?.types, symbols: ctx.sema?.symbols
            )
            let built = try emitter.buildModule()
            defer {
                bindings.disposeModule(built.module)
                if built.ownsContext { bindings.disposeContext(built.context) }
            }
            var message: UnsafeMutablePointer<CChar>?
            defer { if let message { bindings.disposeMessageFn(message) } }
            let invalid = verifier(built.module, 2, &message)
            #expect(invalid == 0, "\(message.map { String(cString: $0) } ?? "LLVM verification failed")")
        }
    }
}
