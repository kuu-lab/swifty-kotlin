#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LambdaClosureCapturePrefixTests {
    @Test
    func capturePrefixRequiresValueParametersAndMatchingCallArity() throws {
        let expressionID: Int64 = 42
        let threshold = Int32(-1_500_000 - expressionID * 256)
        let capture = threshold - 1
        let value = Int32(-1_000_000 - expressionID * 256)

        let counts = try #require(LeanParser.closureLambdaCapturePrefixCounts([
            .init(lambdaExprID: expressionID, parameterSymbols: [capture, value, capture - 1], callSiteArities: [3]),
            .init(lambdaExprID: expressionID, parameterSymbols: [capture], callSiteArities: [1]),
            .init(lambdaExprID: expressionID, parameterSymbols: [capture, value], callSiteArities: [1]),
            .init(lambdaExprID: expressionID, parameterSymbols: [value, capture], callSiteArities: [2]),
            .init(lambdaExprID: expressionID, parameterSymbols: [threshold, value], callSiteArities: [2]),
            .init(lambdaExprID: expressionID, parameterSymbols: [capture, capture - 1, value], callSiteArities: [2, 3]),
            .init(lambdaExprID: -1, parameterSymbols: [-1_499_745, -1_000_256], callSiteArities: [2]),
        ]))

        #expect(counts == [1, 0, 0, 0, 0, 2, 1])
    }

    @Test(arguments: [true, false])
    func callSiteArityIsIndexedBySymbolOrLambdaName(symbolCall: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let lambdaSymbol = SymbolID(rawValue: 2)
        let lambdaName = interner.intern("kk_lambda_7")
        let captureSymbol = SymbolID(rawValue: -2_000_007)
        let valueSymbol = SymbolID(rawValue: -1_000_007)
        let lambdaValue = arena.appendExpr(.symbolRef(valueSymbol), type: types.intType)
        let lambda = KIRFunction(
            symbol: lambdaSymbol,
            name: lambdaName,
            params: [
                KIRParameter(symbol: captureSymbol, type: types.intType),
                KIRParameter(symbol: valueSymbol, type: types.intType),
            ],
            returnType: types.intType,
            body: [.returnValue(lambdaValue)],
            isSuspend: false,
            isInline: false
        )
        let result = arena.appendExpr(.temporary(0), type: types.intType)
        let main = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: types.intType,
            body: [
                .call(
                    symbol: symbolCall ? lambdaSymbol : nil,
                    callee: symbolCall ? interner.intern("different_name") : lambdaName,
                    arguments: [
                        arena.appendExpr(.intLiteral(40), type: types.intType),
                        arena.appendExpr(.intLiteral(2), type: types.intType),
                    ],
                    result: result,
                    canThrow: false
                ),
                .returnValue(result),
            ],
            isSuspend: false,
            isInline: false
        )
        let mainID = arena.appendDecl(.function(main))
        let lambdaID = arena.appendDecl(.function(lambda))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainID, lambdaID])],
            arena: arena
        )
        let ctx = makeKIRContext(moduleName: "ClosureCaptureCallSiteIndex", interner: interner)

        #expect(LambdaClosureConversionPass().shouldRun(module: module, ctx: ctx))
    }
}
#endif
