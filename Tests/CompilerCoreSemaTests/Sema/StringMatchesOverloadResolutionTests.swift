import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringMatchesOverloadResolutionTests {
    @Test(arguments: [false, true])
    func requiresAnApplicableDeclaration(bundled: Bool) throws {
        let manager = SourceManager()
        let path = "string-matches-overload.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun invalid(value: String) { value.matches(42) }
        """.utf8))
        if bundled {
            _ = manager.addFile(path: "__bundled_kotlin/text/MatchesOverloadFixture.kt", contents: Data("""
            package kotlin.text
            public class Regex
            public infix fun String.matches(regex: Regex): Boolean = true
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringMatchesOverload", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
    }
}
