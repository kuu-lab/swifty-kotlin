@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringSubstringRangeResolutionTests {
    @Test
    func structuralStringSelectsExactRangeAndLexicalOverloads() throws {
        let path = "substring-range.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        package lexical
        fun String.substring(tag: Boolean): Int = 42
        fun nominal(value: String, r: IntRange): String = value.substring(range = r)
        fun literal(value: String): String = value.substring(1..2)
        fun safe(value: String?, r: IntRange): String? = value?.substring(r)
        fun user(value: String): Int = value.substring(tag = true)
        fun charSequence(value: CharSequence, r: IntRange): String = value.substring(r)
        """.utf8))
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let receiver = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: receiver.path, contents: receiver.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/ranges/IntRangeFixture.kt", contents: Data("""
        package kotlin.ranges
        class IntRange
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/SubstringRangeFixture.kt", contents: Data("""
        package kotlin.text
        fun String.substring(range: IntRange): String = this
        fun CharSequence.substring(range: IntRange): String = "sequence"
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringSubstringRangeResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var receiverTypes: [TypeID] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "substring" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let fq = symbol.fqName.map(context.interner.resolve)
                #expect(fq == (receiverTypes.count == 3 ? ["lexical", "substring"] : ["kotlin", "text", "substring"]))
                receiverTypes.append(try #require(signature.receiverType))
            default:
                continue
            }
        }
        #expect(receiverTypes.count == 5)
        #expect(receiverTypes.prefix(4).allSatisfy { $0 == sema.types.stringType })
        #expect(receiverTypes.last != sema.types.stringType)
    }
}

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
