#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionContainsSkipsOptionalProgressionDeclarations() throws {
        let source = "fun main() { println(\"ab\".contains(\"a\")) }"
        let path = "Probe.kt"
        let options = CompilerOptions(moduleName: "Probe", inputs: [path], outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault())
        let sources = SourceManager()
        _ = sources.addFile(path: path, contents: Data(source.utf8), origin: .user)
        let context = CompilationContext(options: options, sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
        try JVMStdlibCatalog.injectDeclarations(into: context)

        // Mandatory range interfaces support the always-loaded nominal declarations.
        // Only the optional progression function groups should be skipped.
        #expect(sources.containsFile(path: "<kswiftk-jvm>/rangeFunctions.kt"))
        #expect(!sources.containsFile(path: "<kswiftk-jvm>/int-progression-functions.kt"))
        #expect(!sources.containsFile(path: "<kswiftk-jvm>/char-progression-functions.kt"))

        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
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
