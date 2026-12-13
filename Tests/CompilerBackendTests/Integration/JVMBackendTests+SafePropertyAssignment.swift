#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func safePropertyAssignmentSkipsRightHandSideForNull() throws {
        let source = """
        class Item(var text: String)
        class Outer(val item: Item?)
        fun value(): String { println("rhs"); return "set" }
        fun outer(item: Item?): Outer { println("receiver"); return Outer(item) }
        fun write(item: Item?) { outer(item).item?.text = value() }
        fun main() {
            write(null)
            val item = Item("start")
            write(item)
            println(item.text)
        }
        """
        try assertJVMOutput(source, expected: "receiver\nreceiver\nrhs\nset\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
