#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallsInPlacePromotionLeanTests {
    @Test
    func selectsAndDeduplicatesCapturesByParameterSymbol() {
        let exact = SymbolID(rawValue: 10)
        let repeated = SymbolID(rawValue: 20)
        let optional = SymbolID(rawValue: 30)
        let unknown = SymbolID(rawValue: 40)
        let missing = SymbolID(rawValue: 50)
        let unmapped = SymbolID(rawValue: 60)
        let invalidArgument = SymbolID(rawValue: 70)
        let shared = SymbolID(rawValue: 100)
        let exactOnly = SymbolID(rawValue: 101)
        let repeatedOnly = SymbolID(rawValue: .max)
        let ignored = SymbolID(rawValue: 103)
        let parameterSymbols = [exact, optional, repeated, unknown, unmapped, invalidArgument, exact]
        let mapping = [2: 0, 4: 1, 1: 2, 3: 3, 12: 5, 0: 6]
        let effects: [ContractCallsInPlaceEffect] = [
            .init(parameterSymbol: exact, kind: .exactlyOnce),
            .init(parameterSymbol: repeated, kind: .atLeastOnce),
            .init(parameterSymbol: optional, kind: .atMostOnce),
            .init(parameterSymbol: unknown, kind: .unknown),
            .init(parameterSymbol: missing, kind: .exactlyOnce),
            .init(parameterSymbol: unmapped, kind: .exactlyOnce),
            .init(parameterSymbol: invalidArgument, kind: .exactlyOnce),
        ]
        let captures = [[ignored], [shared, repeatedOnly], [shared, exactOnly, exactOnly], [ignored], [ignored]]

        let candidates = LeanParser.callsInPlacePromotionCandidates(
            isSafeCall: false,
            parameterSymbols: parameterSymbols,
            parameterMapping: mapping,
            effects: effects,
            initializedByArgument: captures
        )
        #expect(candidates.count == 3)
        #expect(Set(candidates) == [shared, exactOnly, repeatedOnly])
        #expect(LeanParser.callsInPlacePromotionCandidates(
            isSafeCall: true,
            parameterSymbols: parameterSymbols,
            parameterMapping: mapping,
            effects: effects,
            initializedByArgument: captures
        ).isEmpty)
    }

    @Test
    func mapsNamedLambdasAndRequiresAnUnconditionalCall() throws {
        let contracts = """
        package kotlin.contracts
        enum class InvocationKind { EXACTLY_ONCE, AT_LEAST_ONCE, AT_MOST_ONCE }
        interface CallsInPlace
        interface ContractBuilder {
            fun <T> callsInPlace(lambda: () -> T, kind: InvocationKind): CallsInPlace
        }
        fun contract(builder: ContractBuilder.() -> Unit) {}
        """
        let source = """
        import kotlin.contracts.*

        fun String.invokeBlocks(first: () -> Unit, second: () -> Unit, maybe: () -> Unit) {
            contract {
                callsInPlace(first, InvocationKind.EXACTLY_ONCE)
                callsInPlace(second, InvocationKind.AT_LEAST_ONCE)
                callsInPlace(maybe, InvocationKind.AT_MOST_ONCE)
            }
            first()
            second()
            second()
        }

        fun unconditional(receiver: String): Int {
            var shared: Int
            var definite: Int
            var repeated: Int
            receiver.invokeBlocks(
                maybe = {},
                second = { shared = 2; repeated = 3 },
                first = { shared = 1; definite = 4 }
            )
            return shared + definite + repeated
        }

        fun safe(receiver: String?): Int {
            var conditional: Int
            receiver?.invokeBlocks(maybe = {}, second = {}, first = { conditional = 5 })
            return conditional
        }

        fun optional(receiver: String): Int {
            var skipped: Int
            receiver.invokeBlocks(maybe = { skipped = 6 }, second = {}, first = {})
            return skipped
        }
        """
        _ = try semaContext(
            from: [contracts, source],
            expecting: [
                .error("KSWIFTK-SEMA-0031", containing: "conditional"),
                .error("KSWIFTK-SEMA-0031", containing: "skipped"),
            ],
            includeStdlib: false
        )
    }
}
#endif
