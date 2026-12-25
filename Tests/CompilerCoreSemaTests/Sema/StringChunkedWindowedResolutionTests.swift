@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringChunkedDeclarationResolutionTests {
    @Test
    func ordinaryOverloadUsesCharSequenceDeclarationAndNamedSize() throws {
        let context = try analyze("""
        fun direct(text: String): List<String> = text.chunked(size = 2)
        fun nominal(text: CharSequence): List<String> = text.chunked(2)
        fun safe(text: String?): List<String>? = text?.chunked(2)
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let name = context.interner.intern("chunked")
        var owners: [[String]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard callee == name else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
                owners.append(decl.fqName.map(context.interner.resolve))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes == [sema.types.intType])
            default:
                continue
            }
        }
        #expect(owners == Array(repeating: ["kotlin", "text", "chunked"], count: 3))
    }

    @Test
    func userDeclaresAnIndependentOverloadWithoutBundledStdlib() throws {
        let context = try analyze("""
        fun String.chunked(value: Boolean): Int = if (value) 1 else 0
        fun user(text: String): Int = text.chunked(true)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func missingAndMismatchedChunkingAreDiagnosed(bundled: Bool) throws {
        let context = try analyze(#"fun invalid(text: String) { text.chunked("two") }"#, bundled: bundled)
        let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-chunked-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/collections/ListFixture.kt",
                contents: Data("package kotlin.collections\npublic interface List<out T>".utf8), origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/ChunkedFixture.kt", contents: Data("""
            package kotlin.text
            external fun CharSequence.chunked(size: Int): List<String>
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringChunkedDeclaration", inputs: [path],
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
struct StringWindowedDeclarationResolutionTests {
    @Test
    func ordinaryOverloadUsesCharSequenceDeclarationAndNamedSize() throws {
        let context = try analyze("""
        fun direct(text: String): List<String> = text.windowed(size = 2)
        fun nominal(text: CharSequence): List<String> = text.windowed(2, 2)
        fun safe(text: String?): List<String>? = text?.windowed(2, step = 2, partialWindows = true)
        """, bundled: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let name = context.interner.intern("windowed")
        var owners: [[String]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard callee == name else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
                owners.append(decl.fqName.map(context.interner.resolve))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes == [sema.types.intType, sema.types.intType, sema.types.booleanType])
            default:
                continue
            }
        }
        #expect(owners == Array(repeating: ["kotlin", "text", "windowed"], count: 3))
    }

    @Test
    func userDeclaresAnIndependentOverloadWithoutBundledStdlib() throws {
        let context = try analyze("""
        fun String.windowed(value: Boolean): Int = if (value) 1 else 0
        fun user(text: String): Int = text.windowed(true)
        """, bundled: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func missingAndMismatchedWindowingAreDiagnosed(bundled: Bool) throws {
        let context = try analyze(#"fun invalid(text: String) { text.windowed("two") }"#, bundled: bundled)
        let code = bundled ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0024"
        #expect(context.diagnostics.diagnostics.contains { $0.code == code }, "\(context.diagnostics.diagnostics)")
    }

    private func analyze(_ source: String, bundled: Bool) throws -> CompilationContext {
        let path = "string-windowed-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/collections/ListFixture.kt",
                contents: Data("package kotlin.collections\npublic interface List<out T>".utf8), origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/WindowedFixture.kt", contents: Data("""
            package kotlin.text
            external fun CharSequence.windowed(size: Int, step: Int = 1, partialWindows: Boolean = false): List<String>
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringWindowedDeclaration", inputs: [path],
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
struct StringWindowedSequenceTransformResolutionTests {
    @Test
    func infersNullableResultAndKeepsLexicalOverload() throws {
        let manager = SourceManager()
        let path = "string-windowed-sequence-transform-declaration.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun String.windowedSequence(size: Int, transform: (String) -> String): String = transform(this)
        fun ordinary(text: CharSequence) {
            val mapped = text.windowedSequence(2) { w -> if (w[0] == 'a') w.length else null }
            val checked: Sequence<Int?> = mapped
            val contextual: Sequence<Char> = text.windowedSequence(partialWindows = true, size = 2, step = 1) { w -> w[0] }
        }
        fun own(nullableText: String?) {
            val lexical: String? = nullableText?.windowedSequence(2) { w -> w + "!" }
        }
        """.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(bundled.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/WindowedSequenceTransformFixture.kt", contents: Data("""
        package kotlin.text
        external fun <R> CharSequence.windowedSequence(
            size: Int, step: Int = 1, partialWindows: Boolean = false, transform: (CharSequence) -> R
        ): Sequence<R>
        """.utf8), origin: .bundledStdlib)
        let sequence = try #require(bundled.first { $0.path == "__bundled_kotlin/sequences/Sequence.kt" })
        _ = manager.addFile(path: sequence.path, contents: sequence.contents, origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringWindowedSequenceTransformResolution", inputs: [path],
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
        var mappings: [[Int: Int]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "windowedSequence" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                selected.append(symbol.fqName.map(context.interner.resolve))
                typeArguments.append(binding.substitutedTypeArguments)
                mappings.append(binding.parameterMapping)
            default:
                continue
            }
        }
        #expect(selected == [["kotlin", "text", "windowedSequence"], ["kotlin", "text", "windowedSequence"], ["windowedSequence"]])
        #expect(mappings == [[0: 0, 1: 3], [0: 2, 1: 0, 2: 1, 3: 3], [0: 0, 1: 1]])
        #expect(typeArguments == [[sema.types.makeNullable(sema.types.intType)], [sema.types.charType], []])
    }
}

@Suite
struct StringWindowedTransformResolutionTests {
    @Test
    func infersNullableResultAndKeepsLexicalOverload() throws {
        let manager = SourceManager()
        let path = "string-windowed-transform-declaration.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun String.windowed(size: Int, transform: (String) -> String): String = transform(this)
        fun ordinary(text: CharSequence) {
            val mapped = text.windowed(2) { w -> if (w[0] == 'a') w.length else null }
            val checked: List<Int?> = mapped
            val contextual: List<Char> = text.windowed(partialWindows = true, size = 2, step = 1) { w -> w[0] }
        }
        fun own(nullableText: String?) {
            val lexical: String? = nullableText?.windowed(2) { w -> w + "!" }
        }
        """.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(bundled.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/WindowedTransformFixture.kt", contents: Data("""
        package kotlin.text
        external fun <R> CharSequence.windowed(
            size: Int, step: Int = 1, partialWindows: Boolean = false, transform: (CharSequence) -> R
        ): List<R>
        external fun <R> CharSequence.kswiftkWindowedTransform(
            size: Int, step: Int = 1, partialWindows: Boolean = false, transform: (CharSequence) -> R
        ): List<R>
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringWindowedTransformResolution", inputs: [path],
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
        var mappings: [[Int: Int]] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "windowed" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                selected.append(symbol.fqName.map(context.interner.resolve))
                typeArguments.append(binding.substitutedTypeArguments)
                mappings.append(binding.parameterMapping)
            default:
                continue
            }
        }
        #expect(selected == [["kotlin", "text", "windowed"], ["kotlin", "text", "windowed"], ["windowed"]])
        #expect(mappings == [[0: 0, 1: 3], [0: 2, 1: 0, 2: 1, 3: 3], [0: 0, 1: 1]])
        #expect(typeArguments == [[sema.types.makeNullable(sema.types.intType)], [sema.types.charType], []])
    }
}
