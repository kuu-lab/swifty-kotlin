#if canImport(Testing)
import Foundation
import Testing
@testable import CompilerCore

extension JVMBackendTests {
    @Test
    func jvmPostfixCallsPreserveMultilineStatementBoundaries() throws {
        let source = """
        class Box(var value: Int)

        fun main() {
            val box: Any = Box(1)
            println("before")
            (box as Box).value = 3
            val value = when (box.value) {
                3 -> "matched"
                else -> "different"
            }.uppercase()
            println(value)
            println(box.value == 3
                && value == "MATCHED")
            println(box.value)
        }
        """

        try assertJVMOutput(source, expected: "before\nMATCHED\ntrue\n3\n", runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
