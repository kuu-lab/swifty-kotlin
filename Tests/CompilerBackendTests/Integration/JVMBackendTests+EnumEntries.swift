#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func plainEnumEntriesInheritEnumCompareTo() throws {
        try withWorkspace { root in
            let result = try compile("""
            enum class DeprecationLevel { WARNING, ERROR, HIDDEN }
            fun main() {
                println(DeprecationLevel.WARNING)
                println(DeprecationLevel.HIDDEN.compareTo(DeprecationLevel.WARNING))
            }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            #expect(!result.1.contains { $0.code == "KSWIFTK-SEMA-ABSTRACT" })
            let arguments = ["-jar", root.appendingPathComponent("hello.jar").path]
            let execution = try java(arguments)
            #expect(execution.stdout == "WARNING\n2\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
