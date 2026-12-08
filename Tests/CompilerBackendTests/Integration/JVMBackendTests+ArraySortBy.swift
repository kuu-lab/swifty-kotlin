#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func genericArraySortByCompilesAndRuns(mode: EmitMode) throws {
        let source = """
        fun main() {
            val values: Array<out Int> = arrayOf(1, 2)
            values.sortBy { -it }
            println(values.toList())
            println(arrayOf(2, 1).sortedByDescending { it })
            println(arrayOf("a", "bb", "c").sortedByDescending { if (it.length == 1) null else it.length })
        }
        """
        let runtime = try m11Runtime()
        try assertJVMOutput(source, expected: "[2, 1]\n[2, 1]\n[bb, a, c]\n", mode: mode, runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
