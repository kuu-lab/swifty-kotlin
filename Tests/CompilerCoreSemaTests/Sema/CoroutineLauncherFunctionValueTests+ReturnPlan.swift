#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension CoroutineLauncherFunctionValueTests {
    @Test
    func coroutineReturnPlanBindsOnlyAsyncElements() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let path = directory.appendingPathComponent("probe.kt").path
        let buildersPath = directory.appendingPathComponent("builders.kt").path
        let ctx = makeCompilationContext(inputs: [path, buildersPath], includeStdlib: false)
        let file = ctx.sourceManager.addFile(path: path, contents: Data("""
        import kotlinx.coroutines.*

        fun probe() = runBlocking {
            val block: suspend CoroutineScope.() -> Int? = { null }
            val literalTask = async { "result" }
            val functionTask = this.async(block = block)
            val timed = withTimeoutOrNull(50L) { "result" }
            val scoped = coroutineScope { "result" }
        }
        """.utf8))
        _ = ctx.sourceManager.addFile(path: buildersPath, contents: Data("""
        package kotlinx.coroutines

        import kotlin.internal.KsSymbolName

        interface BuilderDeferred<out T>

        @KsSymbolName("kk_coroutine_scope_async")
        external fun <T> CoroutineScope.async(block: suspend CoroutineScope.() -> T): BuilderDeferred<T>

        @KsSymbolName("kk_with_timeout_or_null_throwing")
        external suspend fun <T> withTimeoutOrNull(timeMillis: Long, block: suspend CoroutineScope.() -> T): Any?

        external suspend fun <T> coroutineScope(block: suspend CoroutineScope.() -> T): Any?
        """.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        assertExpectedDiagnostics([], in: ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var initializers: [String: ExprID] = [:]
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            if case let .localDecl(name, _, _, initializer?, _, _, _) = ast.arena.expr(expr),
               ast.arena.exprRange(expr)?.start.file == file
            {
                initializers[ctx.interner.resolve(name)] = initializer
            }
        }

        let nullableInt = sema.types.makeNullable(sema.types.intType)
        for (name, expected) in [("literalTask", sema.types.stringType), ("functionTask", nullableInt)] {
            let initializer = try #require(initializers[name])
            #expect(sema.bindings.deferredElementType(forExpr: initializer) == expected)
            let resultType = try #require(sema.bindings.exprType(for: initializer))
            guard case let .classType(deferred) = sema.types.kind(of: resultType) else {
                Issue.record("Expected a Deferred type for \(name)")
                continue
            }
            #expect(deferred.args == [.out(expected)])
        }

        let nullableString = sema.types.makeNullable(sema.types.stringType)
        for (name, expected) in [("timed", nullableString), ("scoped", sema.types.stringType)] {
            let initializer = try #require(initializers[name])
            #expect(sema.bindings.exprType(for: initializer) == expected)
            #expect(sema.bindings.deferredElementType(forExpr: initializer) == nil)
        }
    }
}
#endif
