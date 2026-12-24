#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSingleByteCharsetTests {
    @Test
    func singleByteCharsetDecodingAndEncoderControlsMatchJDK() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val all = ByteArray(256) { it.toByte() }
                val latin = String(all, Charsets.ISO_8859_1)
                val ascii = String(all, Charsets.US_ASCII)
                check(latin.length == 256 && ascii.length == 256)
                for (i in 0 until 256) {
                    check(latin[i].code == i)
                    check(ascii[i].code == (if (i < 128) i else 0xfffd))
                }
                println(String(byteArrayOf(), Charsets.US_ASCII).length)
                println(String(byteArrayOf(), Charsets.ISO_8859_1).length)
                val bytes = byteArrayOf(0, 13, 10, 127, -128, -1)
                println(bytes.toString(Charsets.US_ASCII).map { it.code }.joinToString(","))
                println(bytes.toString(Charsets.ISO_8859_1).map { it.code }.joinToString(","))
                val text = String(charArrayOf(
                    65.toChar(), 233.toChar(), 0xD83D.toChar(), 0xDE00.toChar(),
                    0xD800.toChar(), 66.toChar(), 0xDC00.toChar()
                ))
                println(text.toByteArray(Charsets.US_ASCII).joinToString(","))
                println(text.toByteArray(Charsets.ISO_8859_1).joinToString(","))
                println(String(byteArrayOf(0xED.toByte(), 0xA0.toByte(), 0x80.toByte()), Charsets.UTF_8).length)
            }
            """,
            moduleName: "SourceBackedSingleByteCharset",
            expected:
                """
                0
                0
                0,13,10,127,65533,65533
                0,13,10,127,128,255
                65,63,63,63,66,63
                65,-23,63,63,66,63
                1
                """ + "\n"
        )
    }
}
#endif
