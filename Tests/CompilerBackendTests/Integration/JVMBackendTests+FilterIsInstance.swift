#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func reifiedIterableFilteringKeepsOrderAndNullableMatches() throws {
        let stdlib = try ownStdlibLibrary()
        let source = """
        interface Marker
        class Entry(val name: String) : Marker
        inline fun <reified T> selected(values: Iterable<*>): List<T> = values.filterIsInstance<T>()
        fun main() {
            val values: List<Any?> = listOf(Entry("first"), "keep", null, Entry("second"), 4)
            println(values.filterIsInstance<Entry>().map { it.name }.joinToString())
            println(selected<String?>(values).joinToString())
            println(selected<Int>(values).joinToString())
        }
        """
        try assertJVMOutput(source, expected: "first, second\nkeep, null\n4\n", moduleName: "M22", inputName: "Main.kt", classpath: [stdlib.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
