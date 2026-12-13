#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func resultMapPreservesUnconstrainedLambdaResult() throws {
        try assertJVMOutput(
            """
            interface Outcome { val message: String }
            class Value(override val message: String) : Outcome
            fun execute() {}

            fun analyze(run: Boolean): Outcome {
                return if (run) {
                    runCatching { execute() }
                        .map { Value("success") }
                        .getOrElse { Value("failure") }
                } else Value("skipped")
            }

            fun main() {
                println(analyze(true).message)
                println(analyze(false).message)
            }
            """,
            expected: "success\nskipped\n",
            runtimeClasspath: m11Runtime().components(separatedBy: ":"),
            useJarLauncher: false
        )
    }
}
#endif
