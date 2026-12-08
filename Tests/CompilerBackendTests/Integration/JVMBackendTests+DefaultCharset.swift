#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    /// KUU-4649: `Charset.defaultCharset()` must resolve against the JVM JDK
    /// platform declaration of `java.nio.charset.Charset`, not only `forName`.
    @Test
    func charsetDefaultCharsetResolvesAndRunsOnJvm() throws {
        let source = """
        import java.nio.charset.Charset

        fun main() {
            println(Charset.defaultCharset().name())
            val charset: Charset = Charset.defaultCharset()
            println(charset.name() == Charset.forName("UTF-8").name())
        }
        """
        try assertJVMOutput(source, expected: "UTF-8\ntrue\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Dfile.encoding=UTF-8", "-Xverify:all"])
    }
}
#endif
