#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func jvmInlineCallbackCanCallTheSameInlineFunctionAgain() throws {
        let library = try ownStdlibLibrary()
        let source = """
        fun main() {
            println("outer".also { outer ->
                "inner".also { println("$outer/$it") }
            })
        }
        """
        try assertJVMOutput(source, expected: "outer/inner\nouter\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
