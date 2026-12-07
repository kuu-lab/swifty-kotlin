#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmInlineGenericResultBoxesUnit() throws {
        let library = try ownStdlibLibrary()
        let source = """
        fun record() { println("recorded") }

        fun main() {
            val result: Result<Unit> = runCatching { record() }
            println(result.getOrThrow() == Unit)
            println(runCatching { 42 }.getOrThrow())
        }
        """
        try assertJVMOutput(source, expected: "recorded\ntrue\n42\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
