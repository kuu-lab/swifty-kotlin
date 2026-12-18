#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallsInPlacePromotionLeanTests {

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
