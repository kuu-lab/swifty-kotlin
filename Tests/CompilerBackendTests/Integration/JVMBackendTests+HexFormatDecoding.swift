#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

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
        """, "255\n4294967296\n255\n255\n65535\n", includeJVMRuntime: true)
    }
}
#endif
