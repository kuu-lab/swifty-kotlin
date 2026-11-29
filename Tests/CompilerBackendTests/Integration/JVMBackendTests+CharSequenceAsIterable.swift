#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charSequenceAsIterableMatchesRuntimeParity() throws {
        let source = try diffCaseSource("stdlib_kotlin_text_CharSequence_as.kt")
        let expected = [
            "false", "false", "[a, b]", "[a, b]", "[a, b]", "[a, b]", "true", "[]", "[]", "[x, y]", "[x, y]",
        ].joined(separator: "\n") + "\n"

        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: .jvmJar, root: root)
        }
    }

    @Test
    func collectionContainsDoesNotLoadRangeOnlyDeclarations() throws {
        try withWorkspace { root in
            let result = try compile("fun main() { println(\"ab\".contains(\"a\")) }", root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }

    @Test
    func isolatedDownToReversedImportCompiles() throws {
        let source = """
        import kotlin.ranges.reversed
        fun main() { println((5 downTo 1).reversed()) }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }
}
#endif
