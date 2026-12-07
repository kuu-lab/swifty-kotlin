#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charsetAvailableCharsetsResolvesAndRunsOnJvm() throws {
        let source = """
        import java.nio.charset.Charset
        import java.util.SortedMap

        fun main() {
            val available: SortedMap<String, Charset> = Charset.availableCharsets()
            println(available.containsKey("UTF-8"))
            println(available["ISO-8859-1"]?.name())
        }
        """
        try assertJVMOutput(source, expected: "true\nISO-8859-1\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
