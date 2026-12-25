@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringPredicateIndexResolutionTests {
    @Test
    func contextualPredicatesUseDeclaredParameterAndReturnTypes() throws {
        let context = try analyze("""
        fun first(text: String): Int = text.indexOfFirst { it == 'a' }
        fun last(text: String?): Int? = text?.indexOfLast { it == 'b' }
        fun sequence(text: CharSequence): Int = text.indexOfFirst { it == 'c' }
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                let name = context.interner.resolve(callee)
                guard ["indexOfFirst", "indexOfLast"].contains(name) else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(decl.fqName.map(context.interner.resolve) == ["kotlin", "text", name])
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let type = try #require(signature.parameterTypes.first)
                guard case let .functionType(predicate) = sema.types.kind(of: type) else {
                    Issue.record("Expected a declared predicate parameter")
                    continue
                }
                #expect(predicate.params == [sema.types.charType])
                #expect(predicate.returnType == sema.types.booleanType)
                names.append(name)
            default:
                continue
            }
        }
        #expect(names == ["indexOfFirst", "indexOfLast", "indexOfFirst"])
    }

    @Test
    func ordinaryUserOverloadsMayUseDifferentTypesWithoutStdlib() throws {
        let context = try analyze("""
        fun String.indexOfFirst(value: Int): String = "chosen"
        fun mine(text: String): String = text.indexOfFirst(3)
        fun safe(text: String?): String? = text?.indexOfFirst(4)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func missingAndInapplicablePredicatesAreDiagnosed(bundled: Bool) throws {
        for name in ["indexOfFirst", "indexOfLast"] {
            let context = try analyze("fun invalid(text: String) { text.\(name)(42) }", bundled: bundled)
            let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
            #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-predicate-declaration.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/PredicateFixture.kt", contents: Data("""
            package kotlin.text
            fun CharSequence.indexOfFirst(predicate: (Char) -> Boolean): Int = 0
            fun CharSequence.indexOfLast(predicate: (Char) -> Boolean): Int = 0
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringPredicateIndex", inputs: [path],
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
struct StringTrimPredicateResolutionTests {
    @Test
    func contextualPredicatesUseDeclaredParameterAndReturnTypes() throws {
        let context = try analyze("""
        fun trim(text: String): String = text.trim { it == '!' }
        fun trimStart(text: String): String = text.trimStart { it == '!' }
        fun trimEnd(text: String?): String? = text?.trimEnd { it == '!' }
        fun trimSequence(text: CharSequence): CharSequence = text.trim { it == '!' }
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                let name = context.interner.resolve(callee)
                guard ["trim", "trimStart", "trimEnd"].contains(name) else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(decl.fqName.map(context.interner.resolve) == ["kotlin", "text", name])
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let type = try #require(signature.parameterTypes.first)
                guard case let .functionType(predicate) = sema.types.kind(of: type) else {
                    Issue.record("Expected a declared predicate parameter")
                    continue
                }
                #expect(predicate.params == [sema.types.charType])
                #expect(predicate.returnType == sema.types.booleanType)
                names.append(name)
            default:
                continue
            }
        }
        #expect(names == ["trim", "trimStart", "trimEnd", "trim"])
    }

    @Test
    func ordinaryUserOverloadsMayUseDifferentTypesWithoutStdlib() throws {
        let context = try analyze("""
        fun String.trim(value: Int): Int = value
        fun safe(text: String?): Int? = text?.trim(4)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func missingAndInapplicablePredicatesAreDiagnosed(bundled: Bool) throws {
        for name in ["trim", "trimStart", "trimEnd"] {
            let context = try analyze("fun invalid(text: String) { text.\(name)(42) }", bundled: bundled)
            let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
            #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-trim-predicate.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/PredicateFixture.kt", contents: Data("""
            package kotlin.text
            fun String.trim(predicate: (Char) -> Boolean): String = this
            fun String.trimStart(predicate: (Char) -> Boolean): String = this
            fun String.trimEnd(predicate: (Char) -> Boolean): String = this
            fun CharSequence.trim(predicate: (Char) -> Boolean): CharSequence = this
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringTrimPredicate", inputs: [path],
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
struct StringTakeDropPredicateResolutionTests {
    @Test
    func contextualPredicatesUseDeclaredParameterAndReturnTypes() throws {
        let context = try analyze("""
        fun takeWhile(text: String): String = text.takeWhile { it == '!' }
        fun dropWhile(text: String?): String? = text?.dropWhile { it == '!' }
        fun takeSequence(text: CharSequence): CharSequence = text.takeWhile { it == '!' }
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                let name = context.interner.resolve(callee)
                guard ["takeWhile", "dropWhile"].contains(name) else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(decl.fqName.map(context.interner.resolve) == ["kotlin", "text", name])
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let type = try #require(signature.parameterTypes.first)
                guard case let .functionType(predicate) = sema.types.kind(of: type) else {
                    Issue.record("Expected a declared predicate parameter")
                    continue
                }
                #expect(predicate.params == [sema.types.charType])
                #expect(predicate.returnType == sema.types.booleanType)
                names.append(name)
            default:
                continue
            }
        }
        #expect(names == ["takeWhile", "dropWhile", "takeWhile"])
    }

    @Test
    func ordinaryUserOverloadsMayUseDifferentTypesWithoutStdlib() throws {
        let context = try analyze("""
        fun String.takeWhile(value: Int): Int = value
        fun safe(text: String?): Int? = text?.takeWhile(4)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func missingAndInapplicablePredicatesAreDiagnosed(bundled: Bool) throws {
        for name in ["takeWhile", "dropWhile"] {
            let context = try analyze("fun invalid(text: String) { text.\(name)(42) }", bundled: bundled)
            let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
            #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-take-drop-predicate.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/PredicateFixture.kt", contents: Data("""
            package kotlin.text
            fun String.takeWhile(predicate: (Char) -> Boolean): String = this
            fun String.dropWhile(predicate: (Char) -> Boolean): String = this
            fun CharSequence.takeWhile(predicate: (Char) -> Boolean): CharSequence = this
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringTakeDropPredicate", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
