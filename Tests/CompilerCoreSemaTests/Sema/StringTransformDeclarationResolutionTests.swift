@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringMapResolutionTests {
    @Test
    func infersNullableResultAndKeepsLexicalOverload() throws {
        let manager = SourceManager()
        let path = "string-map-declaration.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun String.map(value: Int): String = "chosen"
        fun probe(text: String, nullableText: String?) {
            val mapped = text.map { ch -> if (ch == 'a') 1 else null }
            val checked: List<Int?> = mapped
            val contextual: List<Char> = text.map { ch -> ch }
            val lexical: String? = nullableText?.map(42)
        }
        """.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(bundled.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/MapFixture.kt", contents: Data("""
        package kotlin.text
        external fun <R> CharSequence.map(transform: (Char) -> R): List<R>
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringMapResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var selected: [[String]] = []
        var typeArguments: [[TypeID]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "map" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                selected.append(symbol.fqName.map(context.interner.resolve))
                typeArguments.append(binding.substitutedTypeArguments)
            default:
                continue
            }
        }
        #expect(selected == [["kotlin", "text", "map"], ["kotlin", "text", "map"], ["map"]])
        #expect(typeArguments == [[sema.types.makeNullable(sema.types.intType)], [sema.types.charType], []])
    }
}

@Suite
struct StringMapIndexedResolutionTests {
    @Test
    func infersNullableResultAndKeepsLexicalOverload() throws {
        let manager = SourceManager()
        let path = "string-map-indexed-declaration.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun String.mapIndexed(value: Int): String = "chosen"
        fun probe(text: String, nullableText: String?) {
            val mapped = text.mapIndexed { index, ch -> if (ch == 'a') index else null }
            val checked: List<Int?> = mapped
            val contextual: List<Char> = text.mapIndexed { _, ch -> ch }
            val lexical: String? = nullableText?.mapIndexed(42)
        }
        """.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(bundled.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/MapIndexedFixture.kt", contents: Data("""
        package kotlin.text
        external fun <R> CharSequence.mapIndexed(transform: (Int, Char) -> R): List<R>
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringMapIndexedResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var selected: [[String]] = []
        var typeArguments: [[TypeID]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "mapIndexed" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                selected.append(symbol.fqName.map(context.interner.resolve))
                typeArguments.append(binding.substitutedTypeArguments)
            default:
                continue
            }
        }
        #expect(selected == [["kotlin", "text", "mapIndexed"], ["kotlin", "text", "mapIndexed"], ["mapIndexed"]])
        #expect(typeArguments == [[sema.types.makeNullable(sema.types.intType)], [sema.types.charType], []])
    }
}

@Suite
struct StringMapNotNullResolutionTests {
    @Test
    func infersNonNullResultFromNullableTransformAndKeepsLexicalOverload() throws {
        let manager = SourceManager()
        let path = "string-map-not-null-declaration.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun String.mapNotNull(value: Int): String = "chosen"
        fun probe(text: String, nullableText: String?) {
            val mapped = text.mapNotNull { ch -> if (ch == 'a') 1 else null }
            val checked: List<Int> = mapped
            val contextual: List<Char> = text.mapNotNull { ch -> ch }
            val lexical: String? = nullableText?.mapNotNull(42)
        }
        """.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(bundled.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/MapNotNullFixture.kt", contents: Data("""
        package kotlin.text
        external fun <R : Any> CharSequence.mapNotNull(transform: (Char) -> R?): List<R>
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringMapNotNullResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var selected: [[String]] = []
        var typeArguments: [[TypeID]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "mapNotNull" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                selected.append(symbol.fqName.map(context.interner.resolve))
                typeArguments.append(binding.substitutedTypeArguments)
            default:
                continue
            }
        }
        #expect(selected == [["kotlin", "text", "mapNotNull"], ["kotlin", "text", "mapNotNull"], ["mapNotNull"]])
        #expect(typeArguments == [[sema.types.intType], [sema.types.charType], []])
    }
}

@Suite
struct StringZipWithNextResolutionTests {
    @Test(arguments: [false, true])
    func transformIsInferredFromChosenDeclaration(lexical: Bool) throws {
        let source = lexical
            ? """
            package user
            fun String.zipWithNext(transform: (Char, Char) -> Int): String = "local"
            fun lexical(input: String): String = input.zipWithNext { a, b -> b.code - a.code }
            fun nullable(input: String?): String? = input?.zipWithNext { a, b -> b.code - a.code }
            """
            : """
            fun ordinary(input: CharSequence): List<Int> = input.zipWithNext { a, b -> b.code - a.code }
            fun explicit(input: String): List<String> = input.zipWithNext<String> { a, b -> a.toString() + b.toString() }
            fun nullable(input: String?): List<Int>? = input?.zipWithNext { a, b -> b.code - a.code }
            """
        let context = try analyze(source, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var targets: [[String]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.path(of: range.start.file) == "zip-with-next-user.kt"
            else { continue }
            let callee: InternedString
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _)?, let .safeMemberCall(_, name, _, _, _)?:
                callee = name
            default:
                continue
            }
            guard context.interner.resolve(callee) == "zipWithNext" else { continue }
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            targets.append(symbol.fqName.map(context.interner.resolve))
        }
        let expected = lexical ? ["user", "zipWithNext"] : ["kotlin", "text", "zipWithNext"]
        #expect(targets == Array(repeating: expected, count: lexical ? 2 : 3))
    }

    @Test
    func bootstrapDoesNotInventAnUndeclaredTransform() throws {
        let context = try analyze("""
        fun unavailable(input: String, transform: (Char, Char) -> Int): List<Int> =
            input.zipWithNext(transform)
        """, bundled: false)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func argumentMustMatchDeclaredTransform() throws {
        let context = try analyze("""
        fun invalid(input: String): List<Int> = input.zipWithNext(1)
        """, bundled: true)
        #expect(context.diagnostics.hasError)
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "zip-with-next-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            _ = manager.addFile(path: "__bundled_kotlin/text/StringZipWithNext.kt", contents: Data("""
            package kotlin.text
            public fun <R> CharSequence.zipWithNext(transform: (Char, Char) -> R): List<R> {
                return fixtureResult()
            }

            private external fun <R> fixtureResult(): List<R>
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringZipWithNextResolutionTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
