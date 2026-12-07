#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func receiverBuilderInfersEmptyInitializerAfterSelectingOverloadByArguments() throws {
        let library = try ownStdlibLibrary()
        let source = """
        class Holder<T>(var value: T)
        fun <T> initial(): List<T> = emptyList()
        fun <T> buildState(initialValue: T, block: Holder<T>.() -> Unit): T = Holder(initialValue).apply(block).value
        fun <T> buildState(initialValue: T, key: String, block: Holder<T>.() -> Unit): T = Holder(initialValue).apply(block).value
        fun main() {
            val result = buildState(initialValue = initial(), key = "window") { value = listOf("feature") }
            println(result)
        }
        """
        try assertJVMOutput(source, expected: "[feature]\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
