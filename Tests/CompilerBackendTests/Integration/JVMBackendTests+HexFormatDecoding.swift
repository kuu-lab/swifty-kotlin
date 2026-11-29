#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stringHexDecodingExtensionsCompileAndRun() throws {
        let source = """
        fun main() {
            println("ff".hexToInt())
            println("ff".hexToLong())
            println("ff".hexToShort())
            println("ff".hexToUByte())
            println("ff".hexToUShort())
        }
        """

        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let execution = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(execution.stdout == "255\n255\n255\n255\n255\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
