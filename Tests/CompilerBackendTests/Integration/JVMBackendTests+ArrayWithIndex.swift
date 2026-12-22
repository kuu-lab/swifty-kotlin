#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: ["", "@OptIn(ExperimentalUnsignedTypes::class)", "@ExperimentalUnsignedTypes"])
    func arrayWithIndexHonorsUnsignedOptIn(annotation: String) throws {
        try withWorkspace { root in
            let result = try compile("""
            \(annotation)
            fun indexed(values: UIntArray): Iterable<IndexedValue<UInt>> = values.withIndex()
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let optInDiagnostics = result.1.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
            if annotation.isEmpty {
                #expect(optInDiagnostics.contains {
                    $0.severity == .warning && $0.message.contains("kotlin.ExperimentalUnsignedTypes")
                })
            } else {
                #expect(optInDiagnostics.isEmpty)
            }
        }
    }
}
#endif
