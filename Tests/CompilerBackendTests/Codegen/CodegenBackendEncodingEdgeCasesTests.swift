#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendEncodingEdgeCasesTests {

    @Test
    func testCodegenCompilesHexFormatCustomization() throws {
        let source = """
        @OptIn(ExperimentalStdlibApi::class)
        fun main() {
            val fmt = HexFormat(upperCase = true, byteSeparator = ":", prefix = "0x", suffix = "h", removeLeadingZeros = true)
            println(byteArrayOf(0xDE.toByte(), 0xAD.toByte(), 0xBE.toByte()).toHexString(fmt))
            val encodedInt = 255.toHexString(fmt)
            println(encodedInt)
            println(encodedInt.hexToInt(fmt))
            val encodedLong = 4096L.toHexString(fmt)
            println(encodedLong)
            println(encodedLong.hexToLong(fmt))
            println(0.toHexString(HexFormat(removeLeadingZeros = true)))
            try {
                "ff".hexToInt(HexFormat(prefix = "0x"))
            } catch (e: NumberFormatException) {
                println("missing-prefix")
            }
            try {
                "abc".hexToByteArray()
            } catch (e: NumberFormatException) {
                println("odd-length")
            }
            println(HexFormat.Default.upperCase)
            println(HexFormat(byteSeparator = "-").bytes.byteSeparator)
            val custom = HexFormat(prefix = "0x")
            println(255.toHexString(custom))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "HexFormatCustomization",
            expected:
                """
                DE:AD:BE
                0xFFh
                255
                0x1000h
                4096
                0
                missing-prefix
                odd-length
                false
                -
                0x000000ff
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCompilesHexFormatPropertiesAndDescription() throws {
        let source = """
        fun main() {
            val format = HexFormat.Default
            println(format.upperCase)
            println(format.bytes.byteSeparator)
            println(format.number.minLength)
            println(format.toString())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "HexFormatPropertiesAndDescription",
            expected:
                """
                false

                1
                HexFormat(
                    upperCase = false,
                    bytes = BytesHexFormat(
                        bytesPerLine = 2147483647,
                        bytesPerGroup = 2147483647,
                        groupSeparator = "  ",
                        byteSeparator = "",
                        bytePrefix = "",
                        byteSuffix = ""
                    ),
                    number = NumberHexFormat(
                        prefix = "",
                        suffix = "",
                        removeLeadingZeros = false,
                        minLength = 1
                    )
                )
                """
                + "\n"
        )
    }
}
#endif
