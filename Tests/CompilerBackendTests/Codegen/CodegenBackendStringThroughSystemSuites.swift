#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendStringSurrogateEscapeTests {

    @Test
    func testStringLiteralPreservesIsolatedSurrogateEscapesAsUTF16CodeUnits() throws {
        let source = """
        fun main() {
            println("\\uD83D".length)
            println("\\uD83D".first().code)
            println(("\\uD83D" + "\\uDE00").length)
            println("x\\uD83Dy".length)
            println("\\uDC00".length)
            println("\\uDC00".first().code)
            println("\\uD83D\\uDE00".length)
            println("\\uD83D\\uDE00" == "😀")
            println("\\uFFFF".first().code)
            println('\\uD83D'.code)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringSurrogateEscape",
            expected: "1\n55357\n2\n3\n1\n56320\n2\ntrue\n65535\n55357\n"
        )
    }
}

@Suite
struct CodegenBackendSuspendFunction0SourceTests {
    @Test(arguments: [true, false])
    func testInterceptedSourceBodyPreservesIdentity(allowDefaultStdlibLibrary: Bool) throws {
        let source = """
        import kotlin.coroutines.Continuation
        import kotlin.coroutines.CoroutineContext
        import kotlin.coroutines.EmptyCoroutineContext
        import kotlin.coroutines.resume
        import kotlin.coroutines.intrinsics.createCoroutineUnintercepted
        import kotlin.coroutines.intrinsics.intercepted

        class Probe : Continuation<String> {
            override val context: CoroutineContext
                get() = throw IllegalStateException("context must not be read")
            override fun resumeWith(result: Result<String>) {
                println(result.getOrThrow())
            }
        }

        suspend fun value(): Int = 42

        fun main() {
            val source: Continuation<String> = Probe()
            println(source.intercepted() === source)
            source.intercepted().resume("ok")
            val completion = Continuation<Int>(EmptyCoroutineContext) { result ->
                println(result.getOrThrow())
            }
            println(completion.intercepted() === completion)
            val pending = (::value).createCoroutineUnintercepted(completion)
            println(pending.intercepted() === pending)
            println(pending.intercepted() === pending.intercepted())
            pending.intercepted().resume(Unit)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "InterceptedSourceBody",
            expected: "true\nok\ntrue\ntrue\ntrue\n42\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

@Suite
struct CodegenBackendSystemTimingCompatibilityTests {
    @Test(arguments: [false, true])
    func supportedMeasurementsStillExecute(artifact: Bool) throws {
        let source = """
        import kotlin.system.measureTimeMillis
        import kotlin.system.measureNanoTime
        fun main() {
            var count = 0
            val millis = measureTimeMillis { count += 1 }
            val nanos = measureNanoTime { count += 2 }
            println(millis >= 0)
            println(nanos >= 0)
            println(count)
        }
        """
        try assertKotlinOutput(
            source, moduleName: "SystemTimingCompatibility", expected: "true\ntrue\n3\n",
            allowDefaultStdlibLibrary: artifact
        )
    }
}
#endif
