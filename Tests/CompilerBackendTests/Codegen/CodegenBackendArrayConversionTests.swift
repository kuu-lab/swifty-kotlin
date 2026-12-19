#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendArrayConversionTests {
    @Test
    func longArrayToMutableListPreservesMinValueInsteadOfNull() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val a = longArrayOf(Long.MIN_VALUE, 5L)
                println(a.toMutableList())
            }
            """,
            moduleName: "LongArrayToMutableListMinValue",
            expected: "[-9223372036854775808, 5]\n"
        )
    }

    @Test
    func ulongArrayToMutableListPreservesMaxValueUnsigned() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val a = ulongArrayOf(ULong.MAX_VALUE, 5uL)
                println(a.toMutableList())
            }
            """,
            moduleName: "ULongArrayToMutableListMaxValue",
            expected: "[18446744073709551615, 5]\n"
        )
    }

    @Test
    func uintArrayToMutableListPreservesMaxValueUnsigned() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val a = uintArrayOf(UInt.MAX_VALUE, 5u)
                println(a.toMutableList())
            }
            """,
            moduleName: "UIntArrayToMutableListMaxValue",
            expected: "[4294967295, 5]\n"
        )
    }

    @Test
    func ubyteArrayToMutableListPreservesMaxValueUnsigned() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val a = ubyteArrayOf(UByte.MAX_VALUE, 5u)
                println(a.toMutableList())
            }
            """,
            moduleName: "UByteArrayToMutableListMaxValue",
            expected: "[255, 5]\n"
        )
    }

    @Test
    func ushortArrayToMutableListPreservesMaxValueUnsigned() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val a = ushortArrayOf(UShort.MAX_VALUE, 5u)
                println(a.toMutableList())
            }
            """,
            moduleName: "UShortArrayToMutableListMaxValue",
            expected: "[65535, 5]\n"
        )
    }

    @Test
    func genericArrayToMutableListStillWorks() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val a = arrayOf("x", "y", "z")
                val m = a.toMutableList()
                m.add("w")
                println(m)
            }
            """,
            moduleName: "GenericArrayToMutableListRuntime",
            expected: "[x, y, z, w]\n"
        )
    }

    @Test
    func asListViewsStorageWhileToMutableListCopiesIt() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val a = intArrayOf(1, 2, 3)
                val view = a.asList()
                val copy = a.toMutableList()
                a[0] = 99
                println(view)
                println(copy)
            }
            """,
            moduleName: "ArrayAsListViewVsToMutableListCopy",
            expected: """
            [99, 2, 3]
            [1, 2, 3]

            """
        )
    }
}
#endif
