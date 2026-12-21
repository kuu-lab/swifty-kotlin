#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendArrayJoinToStringTests {

    @Test func testCodegenPrimitiveArrayJoinToStringAssertionsInsideStringReturningFunction() throws {
        let source = """
        import kotlin.test.*

        fun box(): String {
            assertEquals("1, 2, 3", intArrayOf(1, 2, 3).joinToString())
            assertEquals("4, 5, 6", longArrayOf(4L, 5L, 6L).joinToString())
            assertEquals("7, 8, 9", shortArrayOf(7.toShort(), 8.toShort(), 9.toShort()).joinToString())
            assertEquals("10, 11, 12", byteArrayOf(10.toByte(), 11.toByte(), 12.toByte()).joinToString())
            assertEquals("abc", charArrayOf('a', 'b', 'c').joinToString(""))
            assertEquals("1.5, 2.5, -3.5", floatArrayOf(1.5f, 2.5f, -3.5f).joinToString())
            assertEquals("4.5, 5.5, -6.5", doubleArrayOf(4.5, 5.5, -6.5).joinToString())
            assertEquals("13, 14, 4294967295", uintArrayOf(13u, 14u, 4294967295u).joinToString())
            assertEquals("15, 16, 17", ulongArrayOf(15.toULong(), 16.toULong(), 17.toULong()).joinToString())
            assertEquals("18, 19, 40000", ushortArrayOf(18.toUShort(), 19.toUShort(), 40000.toUShort()).joinToString())
            assertEquals("20, 21, 200", ubyteArrayOf(20.toUByte(), 21.toUByte(), 200.toUByte()).joinToString())
            return "OK"
        }

        fun main() { println(box()) }
        """

        try assertKotlinOutput(
            source,
            moduleName: "PrimitiveArrayJoinToStringAssertionsInBox",
            expected: "OK\n"
        )
    }

}
#endif
