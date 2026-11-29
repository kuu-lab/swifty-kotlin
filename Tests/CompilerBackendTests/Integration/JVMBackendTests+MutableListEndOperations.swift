#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mutableListEndOperationsCompileOnJVM(mode: EmitMode) throws {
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
            """, root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }
}
#endif
