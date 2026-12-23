#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {

    @Test
    func mutableMapPutIfAbsentRejectsReadOnlyMap() throws {
        try assertJVMDiagnostics(
            """
        fun main() {
            val values: Map<String, String> = mapOf("a" to "b")
            values.putIfAbsent("c", "d")
        }
        """,
            code: "KSWIFTK-SEMA-0024",
            severity: .error,
            forbidICE: true,
            mode: .jvmClass
        )
    }
}
#endif
