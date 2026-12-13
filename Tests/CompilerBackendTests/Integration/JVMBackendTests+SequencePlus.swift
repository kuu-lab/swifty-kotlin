#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func sequencePlusOverloadsCallKotlinRuntime(mode: EmitMode) throws {
        let source = #"""
        fun main() {
            val first = sequenceOf(1, 2)
            val second = sequenceOf(3)
            println((first + second).toList())
            println(first.plus(second).toList())
            println((first + listOf(4)).toList())
            println((first + arrayOf(5)).toList())
            println((first + 6).toList())
        }
        """#
        let runtime = try m11Runtime()
        try assertJVMOutput(source, expected: "[1, 2, 3]\n[1, 2, 3]\n[1, 2, 4]\n[1, 2, 5]\n[1, 2, 6]\n", mode: mode, runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
