#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct CallableReferenceSuspendArgumentTests {
    @Test func nonSuspendReferencePassedToSuspendParameterUsesSourceABI() throws {
        try assertKotlinOutput("""
        import kotlin.coroutines.*

        fun identity(value: Int): Int = value
        suspend fun apply(block: suspend (Int) -> Int): Int = block(7)

        fun main() {
            val task: suspend () -> Int = { apply(::identity) }
            task.startCoroutine(object: Continuation<Int> {
                override val context: CoroutineContext = EmptyCoroutineContext
                override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
            })
        }
        """, moduleName: "CallableReferenceSuspendArgumentUsesSourceABI", expected: "7\n")
    }
}
#endif
