#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func anonymousObjectInsideMemberIsEmittedAndRuns(mode: EmitMode) throws {
        let source = """
        interface Greeter { fun greet(): String }
        class Factory {
            fun make(): Greeter = object : Greeter {
                override fun greet(): String = "anon-ok"
            }
        }
        fun main() { println(Factory().make().greet()) }
        """
        try assertJVMOutput(source, expected: "anon-ok\n", mode: mode)
    }
}
#endif
