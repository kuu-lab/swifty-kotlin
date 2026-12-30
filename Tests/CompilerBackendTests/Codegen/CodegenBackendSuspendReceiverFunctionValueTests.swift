#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct CodegenBackendSuspendReceiverFunctionValueTests {
    @Test
    func testRunTestAcceptsSuspendExtensionReferences() throws {
        let source = """
        import kotlinx.coroutines.CoroutineScope
        import kotlinx.coroutines.ExperimentalCoroutinesApi
        import kotlinx.coroutines.test.*

        @OptIn(ExperimentalCoroutinesApi::class)
        suspend fun TestScope.fnBody() {
            println("fnref t0=$currentTime")
            advanceTimeBy(9)
            println("fnref t1=$currentTime")
        }

        @OptIn(ExperimentalCoroutinesApi::class)
        fun main() {
            runTest(testBody = TestScope::fnBody)
            val typed: suspend TestScope.() -> Unit = TestScope::fnBody
            runTest(testBody = typed)
            val inferred = TestScope::fnBody
            runTest(testBody = inferred)
            val scope = TestScope()
            println(scope is TestScope)
            println(scope is CoroutineScope)
            println("done")
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "RunTestSuspendExtensionReferences",
            expected: "fnref t0=0\nfnref t1=9\nfnref t0=0\nfnref t1=9\nfnref t0=0\nfnref t1=9\ntrue\ntrue\ndone\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testRunTestPreservesStoredForwardedAndLiteralCaptures() throws {
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.test.*

        @OptIn(ExperimentalCoroutinesApi::class)
        fun execute(body: suspend TestScope.() -> Unit) {
            runTest(testBody = body)
        }

        @OptIn(ExperimentalCoroutinesApi::class)
        fun main() {
            val label = "v"
            val number = 7
            val body: suspend TestScope.() -> Unit = {
                println("$label:$number:$currentTime")
                advanceTimeBy(3)
                println("$label:$number:$currentTime")
            }
            runTest(testBody = body)
            execute(body)
            runTest { println("$label:$currentTime") }
            println("done")
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "RunTestSuspendReceiverCaptures",
            expected: "v:7:0\nv:7:3\nv:7:0\nv:7:3\nv:0\ndone\n"
        )
    }
}
#endif
