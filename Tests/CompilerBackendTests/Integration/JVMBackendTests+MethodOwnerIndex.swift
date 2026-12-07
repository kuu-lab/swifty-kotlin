#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func methodOwnerIndexPreservesDataClassAndDelegationBehavior(mode: EmitMode) throws {
        let source = """
        interface Box<T> { fun get(): T }
        data class Item(val id: Int, val label: String)
        class StringBox(val s: String) : Box<String> {
            override fun get(): String = s
        }
        class DelegatingBox(b: Box<String>) : Box<String> by b
        fun main() {
            val item = Item(1, "x")
            println(item.copy(id = 2).component2())
            println(StringBox("hello").get())
            println(DelegatingBox(StringBox("world")).get())
        }
        """
        try assertJVMOutput(source, expected: "x\nhello\nworld\n", mode: mode)
    }
}
#endif
