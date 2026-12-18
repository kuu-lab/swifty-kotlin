#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    private static let invalidDeferredLocalSources = [
        "fun main() { var value: Int; println(value) }",
        "fun main() { val value: Int; value = 1; value = 2 }",
        "fun read(flag: Boolean) { val value: Int; if (flag) value = 1; println(value) }",
        "fun read(flag: Boolean) { var value: Int; while (flag) { value = 1 }; println(value) }",
        "fun main() { var value: Int; value += 1 }",
        "fun main() { val value: Int; val initialize = { value = 1 }; initialize(); println(value) }",
    ]

    @Test
    func deferredLocalsRejectInvalidInitializationBeforeReplacingOutput() throws {
        try withWorkspace { root in
            let output = root.appendingPathComponent("hello.jar")
            let original = Data("previous output".utf8)
            try original.write(to: output)
            for source in Self.invalidDeferredLocalSources {
                let result = try compile(source, root: root, mode: .jvmJar)
                #expect(result.0 != 0)
                #expect(result.1.contains { $0.severity == .error && $0.code.hasPrefix("KSWIFTK-SEMA") })
                #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
                #expect(try Data(contentsOf: output) == original)
            }
        }
    }

    @Test
    func deferredLocalsPreserveClassDirectoryWhenInitializationIsRejected() throws {
        try withWorkspace { root in
            let output = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let marker = output.appendingPathComponent("marker")
            let original = Data("previous output".utf8)
            try original.write(to: marker)
            for source in Self.invalidDeferredLocalSources {
                let result = try compile(source, root: root, mode: .jvmClass)
                #expect(result.0 != 0)
                #expect(try Data(contentsOf: marker) == original)
                #expect(try FileManager.default.contentsOfDirectory(atPath: output.path) == ["marker"])
            }
        }
    }
}
#endif
