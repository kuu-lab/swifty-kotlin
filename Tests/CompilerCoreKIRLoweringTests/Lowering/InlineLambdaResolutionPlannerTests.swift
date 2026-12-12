#if canImport(Testing)
@testable import CompilerCore
import Testing

struct InlineLambdaResolutionPlannerTests {
    @Test
    func multipleProducersRemainDynamic() {
        let symbol = SymbolID(rawValue: 7)
        let decision = LeanInlineLambdaResolutionPlanner.resolve(
            producerCount: 2,
            directSymbol: symbol,
            functionSymbols: [symbol],
            producers: [.init(calleeName: "kk_function_create_1", argumentSymbol: symbol, captureArgument: nil)]
        )
        #expect(decision == nil)
    }

    @Test
    func directSymbolPrecedesProducerAndDoesNotAdoptItsCapture() throws {
        let direct = SymbolID(rawValue: 7)
        let produced = SymbolID(rawValue: 8)
        let capture = KIRExprID(rawValue: 12)
        let decision = try #require(LeanInlineLambdaResolutionPlanner.resolve(
            producerCount: 1,
            directSymbol: direct,
            functionSymbols: [direct, produced],
            producers: [.init(calleeName: "kk_function_create_1", argumentSymbol: produced, captureArgument: capture)]
        ))
        #expect(decision == .init(symbol: direct, captureArgument: nil))
    }

    @Test
    func producerSearchSkipsUnresolvableSitesAndKeepsTheFirstCapture() throws {
        let missing = SymbolID(rawValue: 99)
        let first = SymbolID(rawValue: 20)
        let later = SymbolID(rawValue: 21)
        let firstCapture = KIRExprID(rawValue: 40)
        let laterCapture = KIRExprID(rawValue: 41)
        let decision = try #require(LeanInlineLambdaResolutionPlanner.resolve(
            producerCount: 1,
            directSymbol: missing,
            functionSymbols: [first, later],
            producers: [
                .init(calleeName: "ordinary_call", argumentSymbol: first, captureArgument: firstCapture),
                .init(calleeName: "kk_function_create_1", argumentSymbol: missing, captureArgument: firstCapture),
                .init(calleeName: "kk_function_create_2", argumentSymbol: first, captureArgument: firstCapture),
                .init(calleeName: "kk_suspend_function_create", argumentSymbol: later, captureArgument: laterCapture),
            ]
        ))
        #expect(decision == .init(symbol: first, captureArgument: firstCapture))
    }

    @Test
    func suspendFunctionProducerCanResolveWithoutCapture() throws {
        let symbol = SymbolID(rawValue: 15)
        let decision = try #require(LeanInlineLambdaResolutionPlanner.resolve(
            producerCount: 1,
            directSymbol: nil,
            functionSymbols: [symbol],
            producers: [.init(calleeName: "kk_suspend_function_create", argumentSymbol: symbol, captureArgument: nil)]
        ))
        #expect(decision == .init(symbol: symbol, captureArgument: nil))
    }
}
#endif
