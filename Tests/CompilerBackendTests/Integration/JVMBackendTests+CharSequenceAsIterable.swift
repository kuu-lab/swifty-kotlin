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
        let source = "fun main() { println(\"ab\".contains(\"a\")) }"
        let path = "Probe.kt"
        let options = CompilerOptions(moduleName: "Probe", inputs: [path], outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault())
        let sources = SourceManager()
        _ = sources.addFile(path: path, contents: Data(source.utf8), origin: .user)
        let context = CompilationContext(options: options, sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
        try JVMStdlibCatalog.injectDeclarations(into: context)

        #expect(!sources.containsFile(path: "<kswiftk-jvm>/rangeFunctions.kt"))
        #expect(!sources.containsFile(path: "<kswiftk-jvm>/int-progression-functions.kt"))
        #expect(!sources.containsFile(path: "<kswiftk-jvm>/char-progression-functions.kt"))

        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }

    @Test
    func descendingRangeMembershipMatchesRuntimeParity() throws {
        let source = """
        fun main() {
            println(3 in (5 downTo 1))
            println(0 in (5 downTo 1))
        }
        """
        try withWorkspace { root in
            try runRuntimeParity(source, expected: "true\nfalse\n", mode: .jvmJar, root: root)
        }
    }

    @Test
    func charRangeStepWithVariableEndMatchesRuntimeParity() throws {
        let source = """
        fun main() {
            val end = 'e'
            println(('a'..end step 2).toList())
        }
        """
        try withWorkspace { root in
            try runRuntimeParity(source, expected: "[a, c, e]\n", mode: .jvmJar, root: root)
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
