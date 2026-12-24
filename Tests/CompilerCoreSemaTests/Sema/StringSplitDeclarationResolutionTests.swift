import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringSplitDeclarationResolutionTests {
    @Test
    func ordinaryOverloadsSelectTextCharacterAndRegexDeclarations() throws {
        let context = try analyze("""
        fun text(value: String): List<String> = value.split("|")
        fun character(value: String): List<String> = value.split('|')
        fun regex(value: String, pattern: Regex): List<String> = value.split(pattern)
        fun safe(value: String?): List<String>? = value?.split("|")
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let splitName = context.interner.intern("split")
        var labels: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _)?, let .safeMemberCall(_, name, _, _, _)?:
                guard name == splitName else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", "split"])
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let param = try #require(signature.valueParameterSymbols.first.flatMap(sema.symbols.symbol))
                labels.append(context.interner.resolve(param.name))
            default:
                continue
            }
        }
        #expect(labels == ["delimiter", "delimiters", "regex", "delimiter"])
    }

    @Test
    func acceptsUserDeclaredOverloadWithoutStdlib() throws {
        let context = try analyze("""
        fun String.split(parts: Int): Int = parts
        fun caller(value: String): Int = value.split(3)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func rejectsMissingOrMismatchedSplit(bundled: Bool) throws {
        let context = try analyze("fun invalid(value: String) { value.split(42) }", bundled: bundled)
        let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-split-overload.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            _ = manager.addFile(path: "__bundled_kotlin/collections/ListFixture.kt",
                contents: Data("package kotlin.collections\npublic interface List<out T>".utf8), origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/SplitFixture.kt", contents: Data("""
            package kotlin.text
            public class Regex
            external fun String.split(delimiter: String): List<String>
            external fun String.split(vararg delimiters: Char, ignoreCase: Boolean = false, limit: Int = 0): List<String>
            external fun String.split(regex: Regex): List<String>
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringSplitDeclaration", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
