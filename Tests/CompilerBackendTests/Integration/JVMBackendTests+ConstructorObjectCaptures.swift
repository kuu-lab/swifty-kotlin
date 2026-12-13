#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func objectInitializerIgnoresUnrelatedSecondaryConstructorParameters() throws {
        let source = """
        interface Listener { fun signal() }
        class Entry {
            constructor()
            constructor(other: String, extra: String) { if (other == extra) changes = 8 }
            var changes = 0
            val callback = object : Listener {
                override fun signal() { changes += 1 }
            }
        }
        fun main() {
            val first = Entry()
            val second = Entry("a", "b")
            first.callback.signal()
            second.callback.signal()
            second.callback.signal()
            println(first.changes)
            println(second.changes)
        }
        """
        try assertJVMOutput(source, expected: "1\n2\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
