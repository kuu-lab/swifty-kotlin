@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringContainsResolutionTests {
    @Test
    func choosesRegexAndOrdinaryCharacterOverloads() throws {
        let context = try analyze("""
        fun regexCases(text: String, pattern: Regex): Boolean {
            val member = text.contains(pattern)
            return member
        }
        fun containsWord(text: String): Boolean = text.contains("abc")
        fun containsChar(text: String): Boolean = text.contains('a')
        fun safe(text: String?, pattern: Regex): Boolean? = text?.contains(pattern)
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var overloads: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _)?, let .safeMemberCall(_, name, _, _, _)?:
                guard context.interner.resolve(name) == "contains" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", context.interner.resolve(name)])
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let parameter = try #require(signature.valueParameterSymbols.first.flatMap(sema.symbols.symbol))
                overloads.append(context.interner.resolve(parameter.name))
            default:
                continue
            }
        }
        #expect(overloads == ["regex", "other", "char", "regex"])
    }

    @Test
    func userExtensionsWorkWithoutBundledStdlib() throws {
        let context = try analyze("""
        fun String.contains(value: Int): Int = value
        fun direct(text: String): Int = text.contains(7)
        fun contain(text: String?): Int? = text?.contains(8)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func missingAndMismatchedOverloadsAreDiagnosed(bundled: Bool) throws {
        let context = try analyze("fun invalid(text: String) { text.contains(3) }", bundled: bundled)
        let diagnosticCode = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        #expect(context.diagnostics.diagnostics.contains { $0.code == diagnosticCode }, "\(context.diagnostics.diagnostics)")
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-regex-predicate-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            // Standard Regex, Char, and CharSequence overload shapes only.
            _ = manager.addFile(path: "__bundled_kotlin/text/RegexPredicateFixture.kt", contents: Data("""
            package kotlin.text
            public class Regex
            public operator fun String.contains(regex: Regex): Boolean = true
            public operator fun CharSequence.contains(regex: Regex): Boolean = true
            public operator fun CharSequence.contains(other: CharSequence): Boolean = true
            public operator fun CharSequence.contains(char: Char): Boolean = true
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringContainsResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}

@Suite
struct StringSearchDeclarationResolutionTests {
    @Test
    func keepsStringAndCharacterSearchOverloads() throws {
        let context = try analyze("""
        fun forward(text: String): Int = text.indexOf(string = "ab", startIndex = 1)
        fun forwardChar(text: CharSequence): Int = text.indexOf(char = 'a', ignoreCase = true)
        fun backward(text: String): Int = text.lastIndexOf(string = "ab", ignoreCase = true)
        fun nullable(text: String?): Int? = text?.lastIndexOf(char = 'a', startIndex = 2)
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var needles: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard ["indexOf", "lastIndexOf"].contains(context.interner.resolve(callee)) else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let target = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(target.fqName.map(context.interner.resolve) == ["kotlin", "text", context.interner.resolve(callee)])
                let signature = try #require(sema.symbols.functionSignature(for: target.id))
                let param = try #require(signature.valueParameterSymbols.first.flatMap(sema.symbols.symbol))
                needles.append(context.interner.resolve(param.name))
            default:
                continue
            }
        }
        #expect(needles == ["string", "char", "string", "char"])
    }

    @Test
    func userSearchExtensionsDoNotNeedTheBundledStdlib() throws {
        let context = try analyze("""
        fun String.indexOf(marker: Boolean): Int = if (marker) 2 else 0
        fun String.lastIndexOf(marker: Boolean): Int = if (marker) 4 else 0
        fun forward(text: String): Int = text.indexOf(true)
        fun nullable(text: String?): Int? = text?.lastIndexOf(false)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func diagnosesSearchWithoutAMatchingDeclaration(bundled: Bool) throws {
        for name in ["indexOf", "lastIndexOf"] {
            let context = try analyze("fun invalid(text: String) { text.\(name)(true) }", bundled: bundled)
            let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
            #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-search-overload.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/SearchFixture.kt", contents: Data("""
            package kotlin.text
            fun CharSequence.indexOf(string: String, startIndex: Int = 0, ignoreCase: Boolean = false): Int = 0
            fun CharSequence.indexOf(char: Char, startIndex: Int = 0, ignoreCase: Boolean = false): Int = 0
            fun CharSequence.lastIndexOf(string: String, ignoreCase: Boolean = false): Int = 0
            fun CharSequence.lastIndexOf(string: String, startIndex: Int, ignoreCase: Boolean = false): Int = 0
            fun CharSequence.lastIndexOf(char: Char, ignoreCase: Boolean = false): Int = 0
            fun CharSequence.lastIndexOf(char: Char, startIndex: Int, ignoreCase: Boolean = false): Int = 0
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringSearchDeclaration", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
