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
