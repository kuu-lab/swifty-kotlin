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

    @Test
    func collectionContainsAllPinsBareFactoryArgumentFromReceiver() throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            val list = listOf(1, 2, 3)
            println(list.containsAll(emptyList()))
            println(list.containsAll(listOf()))
            println(setOf("a").containsAll(emptyList()))
            println(mutableListOf(4).containsAll(listOf(4)))
        }
        """,
            expected: "true\ntrue\ntrue\ntrue\n",
            mode: .jvmClass,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif
