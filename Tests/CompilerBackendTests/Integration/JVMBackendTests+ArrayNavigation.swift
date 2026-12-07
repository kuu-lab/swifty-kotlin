#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func jvmArrayFirstOrNullAndLastIndexSupportEnumArrays() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel { BLOG, VIDEO }
        fun main() {
            val channels = Channel.values()
            println(channels.firstOrNull { it == Channel.VIDEO })
            println(channels.firstOrNull { false })
            println(channels.lastIndex)
            println(emptyArray<Channel>().lastIndex)
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\nnull\n1\n-1\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
