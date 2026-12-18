#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCinteropByteArrayToKStringTests {

    @Test
    func testCodegenCinteropByteArrayToKString() throws {
        let source = """
        import kotlinx.cinterop.ExperimentalForeignApi
        import kotlinx.cinterop.toKString

        @OptIn(ExperimentalForeignApi::class)
        fun main() {
            val bytes = "hello".encodeToByteArray()
            println(bytes.toKString())
            println(bytes.toKString(1, 4))
            println(bytes.toKString(0, bytes.size, false))

            val malformed = byteArrayOf((-61).toByte(), 40.toByte())
            println(malformed.toKString().length > 0)
            try {
                println(malformed.toKString(0, 2, true))
            } catch (e: Exception) {
                println("caught: ${e.message}")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CinteropByteArrayToKString",
            expected:
                """
                hello
                ell
                hello
                true
                caught: Input length = 1
                """
                + "\n"
        )
    }

}

@Suite(.serialized)
struct CodegenBackendCollectionCountEdgeCasesTests {
    @Test
    func testCodegenCollectionCountEdgeCases() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3, 4)
            println(values.count())
            println(values.count { it % 2 == 0 })

            val array = arrayOf(1, 2, 3, 4)
            println(array.count())
            println(array.count { it > 2 })

            val map = mapOf("a" to 1, "b" to 2, "c" to 3)
            println(map.count())
            println(map.count { it.value >= 2 })
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionCountEdgeCases", expected: "4\n2\n4\n2\n3\n2\n")
    }

}

@Suite(.serialized)
struct CodegenBackendCollectionDistinctByEdgeCasesTests {

    @Test
    func testCodegenCollectionDistinctByEdgeCases() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3, 4, 5)
            println(values.distinctBy { it % 2 })
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionDistinctByEdgeCases", expected: "[1, 2]\n")
    }
}
#endif
