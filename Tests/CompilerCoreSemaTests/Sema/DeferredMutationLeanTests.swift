@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DeferredMutationLeanTests {
    @Test(arguments: [true, false])
    func onlyTheMappedCallsInPlaceParameterPreservesSmartCasts(writesInPlace: Bool) throws {
        let now = writesInPlace ? "{ value = 5 }" : "{}"
        let later = writesInPlace ? "{}" : "{ value = 5 }"
        _ = try semaContext(
            from: [
                """
                package kotlin.contracts
                enum class InvocationKind { UNKNOWN }
                interface CallsInPlace
                interface ContractBuilder {
                    fun <T> callsInPlace(lambda: () -> T, kind: InvocationKind): CallsInPlace
                }
                fun contract(builder: ContractBuilder.() -> Unit) {}
                """,
                """
                import kotlin.contracts.*

                fun schedule(now: () -> Unit, later: () -> Unit): () -> Unit {
                    contract { callsInPlace(now, InvocationKind.UNKNOWN) }
                    now()
                    return later
                }

                class Payload { fun touch() {} }
                fun probe() {
                    var value: Any = Payload()
                    val deferred = schedule(later = \(later), now = \(now))
                    if (value is Payload) value.touch()
                    deferred()
                }
                """
            ],
            expecting: writesInPlace ? [] : [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
    }

    @Test(arguments: [true, false])
    func distinguishesInlineParametersFromNoinlineParameters(allowsNonLocalReturn: Bool) throws {
        let modifier = allowsNonLocalReturn ? "" : "noinline "
        _ = try semaContext(
            from: """
            inline fun invoke(\(modifier)block: () -> Unit) { block() }
            class Payload { fun touch() {} }
            fun probe() {
                var value: Any = Payload()
                invoke { value = 5 }
                if (value is Payload) value.touch()
            }
            """,
            expecting: allowsNonLocalReturn ? [] : [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
    }
}
