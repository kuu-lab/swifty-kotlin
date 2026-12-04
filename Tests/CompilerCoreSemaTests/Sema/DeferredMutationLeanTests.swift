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
            from: """
            import kotlin.contracts.*

            @OptIn(ExperimentalContracts::class)
            fun schedule(now: () -> Unit, later: () -> Unit): () -> Unit {
                contract { callsInPlace(now, InvocationKind.UNKNOWN) }
                now()
                return later
            }

            fun probe() {
                var value: Any = "text"
                val deferred = schedule(later = \(later), now = \(now))
                if (value is String) println(value.length)
                deferred()
            }
            """,
            expecting: writesInPlace ? [] : [.error("KSWIFTK-SEMA-0024")]
        )
    }
}
