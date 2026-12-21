#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stringToBigDecimalResolvesAndExecutes() throws {
        try assertJVMOutput(
            """
        fun main() {
            println("1.5".toBigDecimal().toString())
            println("42".toBigDecimal().toString())
            println("1.5".toBigDecimal() > "1.4".toBigDecimal())
        }
        """,
            expected: "1.5\n42\ntrue\n",
            mode: .jvmClass
        )
    }

}
#endif
