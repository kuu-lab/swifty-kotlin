#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func jvmArrayFindReturnsFirstMatchAndStopsInvokingPredicate() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel { BLOG, VIDEO, PODCAST }
        fun main() {
            var calls = 0
            println(Channel.values().find { calls += 1; it == Channel.VIDEO })
            println(calls)
            println(Channel.values().find { false })
            println(emptyArray<Channel>().find { error("Called on an empty array") })
            println(arrayOf<String?>(null, "next").find { it != null })
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\n2\nnull\nnull\nnext\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
