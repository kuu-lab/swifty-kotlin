import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringIndentResolutionTests {
    @Test
    func trimMarginChecksArgumentTypeLabelAndTypeArity() throws {
        let path = "indent-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        fun nullableArgument(s: String, prefix: String?): String = s.trimMargin(prefix)
        fun wrongLabel(s: String): String = s.trimMargin(unknown = "!")
        fun unsupportedTypeArgument(s: String): String = s.trimMargin<Int>()
        """.utf8))
        _ = manager.addFile(path: "__bundled_kotlin/text/StringIndent.kt", contents: Data("""
        package kotlin.text
        fun String.trimMargin(marginPrefix: String = "|"): String = this
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringIndentResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002"])
    }
}
