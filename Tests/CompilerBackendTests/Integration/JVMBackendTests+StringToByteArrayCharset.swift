#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stringToByteArrayWithCharsetResolvesAndRunsOnJvm() throws {
        let runtime = try m11Runtime()
        let source = """
        import kotlin.text.Charsets

        fun main() {
            println("é".toByteArray(Charsets.UTF_8).contentToString())
            println("é".toByteArray(Charsets.ISO_8859_1).contentToString())
        }
        """
        try assertJVMOutput(source, expected: "[-61, -87]\n[-23]\n", classpath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }

    @Test
    func stringToByteArrayCharsetFunctionReferenceRunsWithBundledStdlib() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import java.nio.charset.Charset
            import kotlin.text.Charsets

            fun main() {
                val encode: (String, Charset) -> ByteArray = String::toByteArray
                println(encode("é", Charsets.UTF_8).contentToString())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [library.path], expected: "[-61, -87]\n", expectEmptyStderr: true)
        }
    }
}
#endif
