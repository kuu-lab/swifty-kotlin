@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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

@Suite
struct StringToRegexResolutionTests {
    @Test
    func choosesDeclaredArityAndNamedOptionOverloads() throws {
        let context = try analyze("""
        val plain = "abc".toRegex()
        val caseFolded = "abc".toRegex(option = RegexOption.IGNORE_CASE)
        fun choose(options: Set<RegexOption>): Regex = "abc".toRegex(options = options)
        fun safe(pattern: String?): Regex? = pattern?.toRegex()
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calleeName = context.interner.intern("toRegex")
        let bindings = ast.arena.exprs.indices.compactMap { offset -> CallBinding? in
            let exprID = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(exprID) {
            case let .memberCall(_, name, _, _, _)?, let .safeMemberCall(_, name, _, _, _)?:
                guard name == calleeName else { return nil }
                return sema.bindings.callBinding(for: exprID)
            default:
                return nil
            }
        }
        let overloads = try bindings.map { binding in
            let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(decl.fqName.map(context.interner.resolve) == ["kotlin", "text", "toRegex"])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            return signature.valueParameterSymbols.compactMap(sema.symbols.symbol).map {
                context.interner.resolve($0.name)
            }
        }
        #expect(overloads == [[], ["option"], ["options"], []])
    }

    @Test
    func honorsLexicalExtensionWithoutBundledStdlib() throws {
        let context = try analyze("""
        fun String.toRegex(option: Int): Int = option
        fun use(): Int = "abc".toRegex(42)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func undeclaredOrInapplicableOverloadReportsAnError(bundled: Bool) throws {
        let calls = bundled
            ? [#""abc".toRegex(42)"#, #""abc".toRegex(options = RegexOption.IGNORE_CASE)"#]
            : [#""abc".toRegex()"#, #""abc".toRegex(42)"#]
        let diagnosticCode = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        for expression in calls {
            let context = try analyze("fun invalid() { \(expression) }", bundled: bundled)
            #expect(context.diagnostics.diagnostics.contains { $0.code == diagnosticCode }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "to-regex-user.kt"
        let sourceManager = SourceManager()
        _ = sourceManager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            _ = sourceManager.addFile(path: "__bundled_kotlin/collections/SetFixture.kt", contents: Data("""
            package kotlin.collections
            public interface Set<out T>
            """.utf8), origin: .bundledStdlib)
            // Only the semantic declaration shapes from Regex.kt and
            // StringSearchReplace.kt are needed for overload selection.
            _ = sourceManager.addFile(path: "__bundled_kotlin/text/RegexFixture.kt", contents: Data("""
            package kotlin.text
            enum class RegexOption { IGNORE_CASE }
            class Regex
            fun String.toRegex(): Regex = Regex()
            fun String.toRegex(option: RegexOption): Regex = Regex()
            fun String.toRegex(options: Set<RegexOption>): Regex = Regex()
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringToRegexResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: sourceManager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
