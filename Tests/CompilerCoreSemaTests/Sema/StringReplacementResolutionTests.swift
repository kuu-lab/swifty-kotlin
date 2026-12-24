import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringReplacementResolutionTests {
    @Test(arguments: [false, true])
    func replacementUsesDeclaredOverloads(lexical: Bool) throws {
        let source = """
        package user
        \(lexical ? "fun String.replace(oldValue: String, newValue: String): String = newValue" : "")
        fun charReplace(value: String): String = value.replace('a', 'b')
        fun textReplace(value: String): String = value.replace(oldValue = "a", newValue = "b")
        fun regexReplace(value: String, regex: Regex): String = value.replace(regex, "b")
        fun replaceMatch(value: String, regex: Regex): String = value.replace(regex) { it.value }
        fun optionalReplace(value: String?): String? = value?.replaceFirst('a', 'b')
        """
        let context = try analyze(source, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var signatures: [(owner: [String], label: String)] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.path(of: range.start.file) == "replacement-user.kt"
            else { continue }
            let name: InternedString
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                name = callee
            default:
                continue
            }
            guard ["replace", "replaceFirst"].contains(context.interner.resolve(name)) else { continue }
            let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let lastParameter = try #require(signature.valueParameterSymbols.last.flatMap(sema.symbols.symbol))
            signatures.append((symbol.fqName.map(context.interner.resolve), context.interner.resolve(lastParameter.name)))
        }
        #expect(signatures.map(\.owner) == [
            ["kotlin", "text", "replace"],
            lexical ? ["user", "replace"] : ["kotlin", "text", "replace"],
            ["kotlin", "text", "replace"],
            ["kotlin", "text", "replace"],
            ["kotlin", "text", "replaceFirst"],
        ])
        #expect(signatures.map(\.label) == [
            "ignoreCase", lexical ? "newValue" : "ignoreCase", "replacement", "transform", "ignoreCase",
        ])
    }

    @Test(arguments: [false, true])
    func replacementWithoutMatchingDeclarationIsDiagnosed(bundled: Bool) throws {
        let cases = bundled
            ? ["replace('a', \"x\")", "replaceFirst('a', \"x\")", "replace(1, 2)"]
            : ["replaceFirst(\"a\", \"x\")", "replace(\"a\", \"x\")", "replace('a', 'x')"]
        for call in cases {
            let context = try analyze("fun invalid(value: String): String = value.\(call)", bundled: bundled)
            let diagnostics = context.diagnostics.diagnostics
            let expected = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
            #expect(diagnostics.map(\.code) == [expected], "\(call): \(diagnostics)")
        }
    }

    @Test
    func safeReplacementWithoutDeclarationIsDiagnosed() throws {
        let context = try analyze(
            "fun replace(value: String?): String? = value?.replace('a', 'x')",
            bundled: false
        )
        #expect(context.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "replacement-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            // Keep the ordinary StringSearchReplace and StringHOF declaration shapes,
            // with small bodies so this does not build the production stdlib.
            _ = manager.addFile(path: "__bundled_kotlin/text/ReplacementFixture.kt", contents: Data("""
            package kotlin.text
            public class Regex
            public class MatchResult(val value: String)
            public fun String.replace(oldValue: String, newValue: String, ignoreCase: Boolean = false): String = newValue
            public fun String.replace(oldChar: Char, newChar: Char, ignoreCase: Boolean = false): String = ""
            public fun String.replace(regex: Regex, replacement: String): String = replacement
            public fun CharSequence.replace(regex: Regex, transform: (MatchResult) -> CharSequence): String = ""
            public fun String.replaceFirst(oldValue: String, newValue: String, ignoreCase: Boolean = false): String = newValue
            public fun String.replaceFirst(oldChar: Char, newChar: Char, ignoreCase: Boolean = false): String = ""
            public fun String.replaceFirst(regex: Regex, replacement: String): String = replacement
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringReplacementResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
