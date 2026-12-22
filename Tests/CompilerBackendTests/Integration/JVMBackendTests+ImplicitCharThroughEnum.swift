#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        "fun main() { println(code) }",
        "fun String.read(): Int = code",
        "fun main() { val code: String = \"x\"; val value: Int = code }",
        "fun main() { val value: String = 'a'.code }",
        "fun Char?.unsafe(): Int = code",
    ])
    func implicitCharCodeKeepsInvalidReceiverAndValueUsesRejected(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true)
    }
}

extension JVMBackendTests {
    @Test
    func jvmEnumCompanionCanCallValuesWithoutQualifier() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel {
            BLOG, VIDEO;
            companion object {
                fun find(id: String): Channel? = values().firstOrNull { it.name == id }
            }
        }
        fun main() {
            println(Channel.find("VIDEO"))
            println(Channel.find("ABSENT"))
            println(Channel.values().lastIndex)
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\nnull\n1\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
