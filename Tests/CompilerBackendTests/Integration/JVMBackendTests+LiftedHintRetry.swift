#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func incompatibleLiftedListHintsStopAfterOneRetry() throws {
        for (declaration, callee) in [
            ("fun accepts(values: Iterable<String>) {}", "accepts"),
            ("class Owner { class Nested(val values: Iterable<String>) }", "Owner.Nested"),
        ] {
            try withWorkspace { root in
                let rejected = try compile("""
                \(declaration)
                fun main() { \(callee)(listOf(1)) }
                """, root: root, mode: .jvmJar)
                #expect(rejected.0 != 0)
                #expect(rejected.1.contains { $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE")) })
                #expect(!rejected.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
                let output = root.appendingPathComponent("hello.jar")
                #expect(!FileManager.default.fileExists(atPath: output.path))
                let accepted = try compile("""
                \(declaration)
                fun main() { \(callee)(listOf("one", "two")) }
                """, root: root, mode: .jvmJar)
                #expect(accepted.0 == 0, "\(accepted.1.map(\.message))")
            }
        }
    }
}
#endif
