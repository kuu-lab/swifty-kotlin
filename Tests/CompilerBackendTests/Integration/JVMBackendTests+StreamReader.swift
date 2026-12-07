#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func inputStreamReaderUsesRequestedCharsetAndReadsToEnd() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public class Streams {
                public static java.io.InputStream fromBytes(byte[] bytes) {
                    return new java.io.ByteArrayInputStream(bytes);
                }
            }
            """.write(to: root.appendingPathComponent("Streams.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Streams.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Streams
                            import java.io.InputStreamReader

                            fun main() {
                                val utf8: InputStreamReader = Streams.fromBytes(byteArrayOf(-61, -87)).reader()
                                println(utf8.readText())
                                println(utf8.readText().length)
                                val latin1 = Streams.fromBytes(ByteArray(16401) { -23 }).reader(Charsets.ISO_8859_1)
                                val text = latin1.use { it.readText() }
                                println(text.length)
                                println(text[8192])
                            }
                            """,
                root: root,
                expected: "é\n0\n16401\né\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [own.path, classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}
#endif
