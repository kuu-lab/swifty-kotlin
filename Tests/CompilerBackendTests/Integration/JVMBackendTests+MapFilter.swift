#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func mapFilterPreservesIterationOrderAndTheInputMap() throws {
        let stdlib = try ownStdlibLibrary()
        let source = """
        fun main() {
            val items = linkedMapOf("one" to 1, "two" to 2, "three" to 3)
            println(items.filter { it.value % 2 != 0 }.keys.joinToString())
            println(items.filter { entry -> entry.key == "absent" }.isEmpty())
            println(items.toList().map { it.first }.joinToString())
        }
        """
        try assertJVMOutput(source, expected: "one, three\ntrue\none, two, three\n", moduleName: "M22", inputName: "Main.kt", classpath: [stdlib.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
