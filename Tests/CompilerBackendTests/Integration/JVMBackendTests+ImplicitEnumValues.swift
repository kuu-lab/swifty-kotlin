#if canImport(Testing)
@testable import CompilerCore
import Testing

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
