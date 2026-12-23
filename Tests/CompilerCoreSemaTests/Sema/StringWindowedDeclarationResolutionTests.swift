import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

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
