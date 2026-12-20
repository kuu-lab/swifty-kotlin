#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ReifiedCallTokenPlanKIRTests {
    @Test func sourceCallsForwardNullableAndDefinitelyNonNullReifiedTypesAndEraseUnreifiedTypes() throws {
        let source = """
        inline fun <reified T> consume(value: T): Int = 0
        inline fun <reified T> nullableForward(value: T?): Int = consume<T?>(value)
        inline fun <reified U> typedIntersection(value: U & Any): Int = consume<U & Any>(value)
        fun <U> erasedIntersection(value: U & Any): Int = consume<U & Any>(value)
        fun main() {}
        """
        let ctx = try kirContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let consume = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("consume")]))
        let anyToken = RuntimeTypeCheckToken.encode(type: sema.types.anyType, sema: sema, interner: ctx.interner)

        func callArguments(from callerName: String) throws -> (KIRFunction, [KIRExprID]) {
            let caller = try findKIRFunction(named: callerName, in: module, interner: ctx.interner)
            let calls = caller.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction, symbol == consume else { return nil }
                return arguments
            }
            try #require(calls.count == 1)
            return (caller, try #require(calls.first))
        }

        let (nullableCaller, nullableArguments) = try callArguments(from: "nullableForward")
        try #require(nullableArguments.count == 3)
        let nullableToken = nullableArguments[1]
        let nullableParameter = try #require(sema.symbols.functionSignature(for: nullableCaller.symbol)?.typeParameterSymbols.first)
        let forwardedToken = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: nullableParameter)
        #expect(nullableCaller.body.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction,
                  result == nullableToken else { return false }
            return arguments.compactMap(module.arena.expr) == [
                .symbolRef(forwardedToken), .intLiteral(RuntimeTypeCheckToken.nullableFlag),
            ]
        })

        let (typedCaller, typedArguments) = try callArguments(from: "typedIntersection")
        try #require(typedArguments.count == 3)
        let typedParameter = try #require(sema.symbols.functionSignature(for: typedCaller.symbol)?.typeParameterSymbols.first)
        let typedTokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typedParameter)
        #expect(module.arena.expr(typedArguments[1]) == .symbolRef(typedTokenSymbol))
        let typedKTypeSymbol = SyntheticSymbolScheme.reifiedKTypeSymbol(for: typedParameter)
        #expect(typedCaller.body.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction else { return false }
            return arguments.first.flatMap(module.arena.expr) == .symbolRef(typedKTypeSymbol)
                && result == typedArguments[2]
        })

        let (erasedCaller, erasedArguments) = try callArguments(from: "erasedIntersection")
        try #require(erasedArguments.count == 3)
        #expect(module.arena.expr(erasedArguments[1]) == .intLiteral(anyToken))
        #expect(erasedCaller.body.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction else { return false }
            return arguments.first.flatMap(module.arena.expr) == .intLiteral(anyToken)
                && result == erasedArguments[2]
        })
    }
}
#endif
