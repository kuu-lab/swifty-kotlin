@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RunTestDefaultArgumentTests {
    private func addDeclarations(to context: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in [
            "kotlin/internal/Annotations.kt",
            "kotlinx/coroutines/Annotations.kt",
            "kotlinx/coroutines/test/TestBuilders.kt",
        ] {
            let file = try #require(sources.first { $0.path == "__bundled_" + path })
            _ = context.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        }
        let duration = """
        package kotlin.time
        class Duration(val value: Int) {
            companion object {
                val ZERO: Duration get() = Duration(0)
                val Int.seconds: Duration get() = Duration(this)
            }
        }
        """
        _ = context.sourceManager.addFile(path: "__bundled_kotlin/time/Duration.kt",
            contents: Data(duration.utf8), origin: .bundledStdlib)
    }

    private let calls = """
    import kotlin.time.Duration
    import kotlin.time.Duration.Companion.seconds
    import kotlinx.coroutines.test.*
    fun literal() { runTest { } }
    fun stored(body: suspend TestScope.() -> Unit) { runTest(testBody = body) }
    fun zero() { runTest(timeout = Duration.ZERO) { } }
    fun explicit(body: suspend TestScope.() -> Unit) { runTest(timeout = 60.seconds, testBody = body) }
    """

    @Test
    func localExternalLinksAreReservedForBundledDeclarations() throws {
        let ctx = makeContextFromSource("""
        fun probe(value: Int): Int {
            @kotlin.internal.KsSymbolName("private_test_bridge")
            external fun localBridge(input: Int): Int
            return localBridge(value)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0007" && $0.message.contains("@KsSymbolName")
        })
        let sema = try #require(ctx.sema)
        #expect(!sema.symbols.allSymbols().contains {
            sema.symbols.externalLinkNameIfKnown(for: $0.id) == "private_test_bridge"
        })
    }

    @Test(arguments: [false, true])
    func authoredDefaultsSurviveSourceAndLibraryCalls(artifact: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("RunTestDefaults.kklib")
        if artifact {
            let producer = makeCompilationContext(inputs: [], moduleName: "RunTestDefaults",
                emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addDeclarations(to: producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }

        let path = "/virtual/consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], moduleName: "Caller", emit: .object,
            includeStdlib: false, stdlibLibraryPath: artifact ? library.path : nil)
        if !artifact { try addDeclarations(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(calls.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbol = try #require(ctx.symbol("kotlinx.coroutines.test.runTest"))
        #expect(ctx.symbol("kotlinx.coroutines.test.runTestImpl") == nil)
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.valueParameterHasDefaultValues == [true, true, false])
        let module = try #require(ctx.kir)
        for (name, mask) in [("literal", 3), ("stored", 3), ("zero", 1), ("explicit", 1)] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let bits = try #require(body.compactMap { instruction -> KIRExprID? in
                guard case let .call(callee, _, arguments, _, _, _, _, _) = instruction,
                      callee == SyntheticSymbolScheme.defaultStubSymbol(for: symbol),
                      arguments.count == 4 else { return nil }
                return arguments.last
            }.first)
            #expect(body.contains { instruction in
                guard case let .constValue(result, .intLiteral(value)) = instruction else { return false }
                return result == bits && value == Int64(mask)
            })
        }
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        if !artifact {
            let lowered = try #require(ctx.kir)
            let stub = try findKIRFunctionBody(named: "runTest$default", in: lowered, interner: ctx.interner)
            let defaultSeconds = stub.compactMap { instruction -> KIRExprID? in
                guard case let .call(getter?, _, arguments, result, _, _, _, _) = instruction,
                      let getterSymbol = sema.symbols.symbol(getter),
                      getterSymbol.fqName.map(ctx.interner.resolve)
                          == ["kotlin", "time", "Duration", "Companion", "seconds", "$get"],
                      let literal = arguments.last,
                      case .intLiteral(60) = lowered.arena.expr(literal)
                else { return nil }
                return result
            }.first
            let seconds = try #require(defaultSeconds)
            let timeout = try #require(stub.compactMap { instruction -> KIRExprID? in
                guard case let .copy(from, to) = instruction, from == seconds else { return nil }
                return to
            }.first)
            #expect(stub.contains { instruction in
                guard case let .call(_, name, args, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(name) == "kk_test_run_blocking" else { return false }
                return args.count == 4 && args[1] == timeout
            })
            let implementation = try findKIRFunctionBody(named: "runTest", in: lowered, interner: ctx.interner)
            let callees = extractCallees(from: implementation, interner: ctx.interner)
            #expect(callees.contains("kk_test_run_blocking"))
            #expect(!callees.contains("kk_function_value_fn_ptr"))
        }
    }
}
