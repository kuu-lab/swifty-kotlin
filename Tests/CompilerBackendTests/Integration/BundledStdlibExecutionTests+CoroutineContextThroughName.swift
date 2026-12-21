@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testWithTimeoutRunsStoredSuspendReceiverValue() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*

            fun main() = runBlocking {
                val bonus = 42
                val block: suspend CoroutineScope.() -> Int = { bonus }
                println(withTimeout(1000L, block))
            }
            """,
            expectedOutput: "42\n",
            moduleName: "CoroutineLauncherBlockAdapter",
            allowDefaultStdlibLibrary: true
        )
    }
}

extension BundledStdlibExecutionTests {
}
