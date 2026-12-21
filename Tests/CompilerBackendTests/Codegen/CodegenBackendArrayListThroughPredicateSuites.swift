#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendArrayListConstructorTests {
    @Test
    func rejectsNegativeCapacity() throws {
        try assertKotlinOutput(
            """
            fun capacity(): Int {
                println("evaluated")
                return -1
            }
            fun main() {
                try {
                    ArrayList<Int>(capacity())
                    println("accepted")
                } catch (e: IndexOutOfBoundsException) {
                    println("wrong exception")
                } catch (e: IllegalArgumentException) {
                    println("rejected")
                } finally {
                    println("finally")
                }
            }
            """,
            moduleName: "ArrayListNegativeCapacity",
            expected: "evaluated\nrejected\nfinally\n",
            allowDefaultStdlibLibrary: true
        )
    }

}

@Suite
struct CodegenBackendArrayPredicateHOFRegressionTests {

}
#endif
