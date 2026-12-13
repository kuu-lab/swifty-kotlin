#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionContainsAllUsesCollectionArgumentABI(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            val values: MutableList<Any> = mutableListOf("one", 2)
            println(values.containsAll(listOf<Any>("one", 2)))
            println(values.containsAll(listOf<Any>("missing")))
            println(values.containsAll(emptyList<Any>()))
            val readOnly: Collection<Int> = listOf(3, 5)
            println(readOnly.containsAll(listOf(5)))
            println(readOnly.containsAll(listOf(7)))
        }
        """,
            expected: "true\nfalse\ntrue\ntrue\nfalse\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif
