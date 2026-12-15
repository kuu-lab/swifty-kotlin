#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func jvmEnumEntriesFindReturnsFirstMatchAndStopsInvokingPredicate() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel { BLOG, VIDEO, PODCAST }
        fun main() {
            var calls = 0
            println(Channel.entries.find { calls += 1; it == Channel.VIDEO })
            println(calls)
            println(Channel.entries.find { false })
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\n2\nnull\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
