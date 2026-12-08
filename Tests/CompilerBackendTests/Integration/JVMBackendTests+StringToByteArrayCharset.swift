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
            let app = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "app.jar",
                mode: .jvmJar,
                classpath: [library.path]
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            let output = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(output.exitCode == 0, "\(output.stderr)")
            #expect(output.stdout == "[-61, -87]\n")
            #expect(output.stderr.isEmpty)
        }
    }
}
#endif
