#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendArrayListConstructorTests {
    @Test(arguments: [false, true])
    func rejectsNegativeCapacity(allowDefaultStdlibLibrary: Bool) throws {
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
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test
    func preservesEmptyCapacityAndCopyConstructors() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val empty = ArrayList<Int>()
                val zero = ArrayList<Int>(0)
                val hinted = ArrayList<Int>(4)
                println(empty.size)
                println(zero.size)
                println(hinted.size)
                hinted.add(7)
                println(hinted)
                println(hinted is ArrayList<*>)
                val input = mutableListOf(1, 2)
                val copy = ArrayList(input)
                input.add(3)
                copy.add(4)
                println(copy)
                println(input)
            }
            """,
            moduleName: "ArrayListConstructorBoundaries",
            expected: "0\n0\n0\n[7]\ntrue\n[1, 2, 4]\n[1, 2, 3]\n"
        )
    }
}

@Suite
struct CodegenBackendArrayPredicateHOFRegressionTests {

    @Test
    func testCodegenArrayAnyAllNoneWithCapturingPredicateAndEmptyReceiver() throws {
        let source = """
        fun main() {
            val arr = arrayOf(1, 2, 3, 4, 5)
            val threshold = 3
            println(arr.any { it == threshold })
            println(arr.all { it < threshold })

            val empty = arrayOf<Int>()
            println(empty.any { it > 0 })
            println(empty.all { it > 0 })
            println(empty.none { it > 0 })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayAnyAllNoneCapturingAndEmpty",
            expected:
                """
                true
                false
                false
                true
                true
                """ + "\n"
        )
    }

}
#endif
