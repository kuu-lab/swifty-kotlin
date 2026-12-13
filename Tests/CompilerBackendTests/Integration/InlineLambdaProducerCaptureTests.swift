import TestStdlibCache
import Testing

@Suite(.serialized)
struct InlineLambdaProducerCaptureTests {
    @Test
    func inlineCapturedLambdaUsesItsProducerCapture() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            """
            inline fun <T> apply(block: () -> T): T = block()

            fun main() {
                val prefix = "capture:"
                println(apply { prefix + "kept" })
            }
            """,
            expectedOutput: "capture:kept\n",
            moduleName: "InlineLambdaProducerCapture"
        )
    }
}
