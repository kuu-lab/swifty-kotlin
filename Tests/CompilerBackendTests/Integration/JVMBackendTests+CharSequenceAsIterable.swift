#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charSequenceAsIterableExecutesWithBundledJvmRuntime() throws {
        let library = try ownStdlibRuntime()
        let source = try diffCaseSource("stdlib_kotlin_text_CharSequence_as.kt")
        let expected = [
            "[a, b]", "[a, b]", "[a, b]", "[a, b]", "true", "[]", "[]", "[x, y]", "[x, y]",
        ].joined(separator: "\n") + "\n"

        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar, classpath: [library.path])
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let execution = try java(["-cp", root.appendingPathComponent("hello.jar").path + ":" + library.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == expected)
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
