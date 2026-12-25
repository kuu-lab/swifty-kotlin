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
