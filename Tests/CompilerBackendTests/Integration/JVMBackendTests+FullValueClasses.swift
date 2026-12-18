#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func fullValueClassesSupportAbstractInheritance() throws {
        let source = """
            abstract value class Base {
                abstract val first: String
                fun fakeOverridden(): String = first
            }
            abstract value class Child() : Base()
            class Concrete(override val first: String) : Child()
            @JvmInline value class InlineCount(val value: Int)
            fun main() {
                println(Concrete("ok").fakeOverridden())
                println(InlineCount(7).value)
            }
            """
        let runtime = try m11Runtime()
        try assertJVMOutput(source, expected: "ok\n7\n", mode: .jvmJar, flags: ["full-value-classes"], runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
