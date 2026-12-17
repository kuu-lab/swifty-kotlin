#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func mutableListEndOperationsCompileOnJVM() throws {
        try withWorkspace { root in
            let result = try compile("""
            fun main() {
                val values = mutableListOf(2, 3)
                values.addFirst(1)
                values.addLast(4)
                println(values)
                println(values.removeFirst())
                println(values.removeLast())
            }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }
}
#endif
