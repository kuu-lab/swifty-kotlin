import Foundation
import Testing
@testable import CompilerTestSupport
@testable import CompilerCore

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
