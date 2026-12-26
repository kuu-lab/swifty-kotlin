@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ResultObserverCallbackBindingTests {
    @Test func resolvedInlineObserversKeepClosureBearingArguments() throws {
        let ctx = try semaContext(from: """
        fun observe(value: Int) {}
        fun success(result: Result<Int>, offset: Int): Result<Int> =
            result.onSuccess(action = { observe(it + offset) })
        fun callbackReference(result: Result<Int>): Result<Int> =
            result.onSuccess(action = ::observe)
        fun failure(result: Result<Int>?): Result<Int>? =
            result?.onFailure(action = { println(it.message) })
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var observers = 0
        for (id, binding) in sema.bindings.callBindings {
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            let fqName = declaration.fqName.map(ctx.interner.resolve)
            guard fqName == ["kotlin", "Result", "onSuccess"]
                    || fqName == ["kotlin", "Result", "onFailure"]
            else { continue }
            let args: [CallArgument]
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, _, _, values, callRange), let .safeMemberCall(_, _, _, values, callRange):
                (args, range) = (values, callRange)
            default:
                continue
            }
            guard !ctx.sourceManager.path(of: range.start.file).contains("__bundled_") else { continue }
            let callback = try #require(args.first)
            #expect(sema.bindings.isCollectionHOFLambdaExpr(callback.expr))
            #expect(binding.parameterMapping == [0: 0])
            observers += 1
        }
        #expect(observers == 3)
    }

    @Test func lookalikeUserCallbacksAreNotMarked() throws {
        let ctx = try semaContext(from: """
        package sample

        class Result<T>(val value: T) {
            inline fun onSuccess(action: (T) -> Unit): Result<T> {
                action(value)
                return this
            }
            fun onFailure(action: (Throwable) -> Unit): Result<T> = this
        }

        fun test(value: Result<Int>): Result<Int> =
            value.onSuccess { println(it) }.onFailure { println(it.message) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var observers = 0
        for (id, binding) in sema.bindings.callBindings {
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            let fqName = declaration.fqName.map(ctx.interner.resolve)
            guard fqName == ["sample", "Result", "onSuccess"]
                    || fqName == ["sample", "Result", "onFailure"],
                  case let .memberCall(_, _, _, args, _)? = ast.arena.expr(id)
            else { continue }
            let callback = try #require(args.first)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(callback.expr))
            observers += 1
        }
        #expect(observers == 2)
    }

    @Test func validatesArgumentLabelsOnOrdinaryOverloads() throws {
        _ = try semaContext(from: """
        fun invalid(result: Result<Int>) {
            result.onSuccess(bogus = { _: Int -> Unit })
            result.onFailure(bogus = { _: Throwable -> Unit })
        }
        """, expecting: [.error("KSWIFTK-SEMA-0002", count: 2)],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
