import Foundation
import Testing
@testable import CompilerTestSupport
@testable import CompilerCore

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
