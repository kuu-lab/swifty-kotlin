#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func hashSetOfFactoriesResolveWithIncludedRuntime() throws {
        let source = """
        fun main() {
            println(hashSetOf<Int>().isEmpty())
            val values = hashSetOf(1, 8)
            println(values)
            println(values is HashSet<*>)
            println(values is MutableSet<*>)
        }
        """

        try assertJVMOutput(source, expected: "true\n[8, 1]\ntrue\ntrue\n", mode: .jvmJar, includeJVMRuntime: true)
    }
}

extension JVMBackendTests {
    @Test
    func stringHexDecodingExtensionsCompileAndRun() throws {
        try assertJVM("""
        fun main() {
            println("ff".hexToInt())
            println("100000000".hexToLong())
            println("ff".hexToShort())
            println("ff".hexToUByte())
            println("ffff".hexToUShort())
        }
        """, "255\n4294967296\n255\n255\n65535\n", mode: .jvmJar, includeJVMRuntime: true)
    }
}
#endif
