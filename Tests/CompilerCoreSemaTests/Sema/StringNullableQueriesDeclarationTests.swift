import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringNullableQueriesDeclarationTests {
    @Test(arguments: ["isNullOrEmpty", "isNullOrBlank"])
    func missingStringQueryDiagnosedWithoutBundledDeclarations(name: String) throws {
        let context = try analyze("fun test(s: String?): Boolean = s.\(name)()", declareText: false)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func declaredNullableQueriesRetainReceiverContract() throws {
        let context = try analyze("""
        fun empty(s: String?): Int = if (!s.isNullOrEmpty()) s.length else -1
        fun blank(s: CharSequence?): Int = if (!s.isNullOrBlank()) s.length else -1
        """, declareText: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id) else { continue }
            let name = context.interner.resolve(callee)
            guard ["isNullOrEmpty", "isNullOrBlank"].contains(name) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", name])
            names.append(name)
        }
        #expect(names == ["isNullOrEmpty", "isNullOrBlank"])
    }

    private func analyze(_ source: String, declareText: Bool) throws -> CompilationContext {
        let manager = SourceManager()
        let input = "nullable-string-declarations.kt"
        _ = manager.addFile(path: input, contents: Data(source.utf8))
        if declareText {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let receiver = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
            _ = manager.addFile(path: receiver.path, contents: receiver.contents, origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/contracts/ContractFixture.kt", contents: Data("""
            package kotlin.contracts
            @RequiresOptIn annotation class ExperimentalContracts
            interface Returns { infix fun implies(value: Boolean): Unit }
            interface ContractBuilder { fun returns(value: Any?): Returns }
            fun contract(builder: ContractBuilder.() -> Unit) {}
            """.utf8), origin: .bundledStdlib)
            _ = manager.addFile(path: "__bundled_kotlin/text/NullableStringFixture.kt", contents: Data("""
            package kotlin.text
            import kotlin.contracts.ExperimentalContracts
            import kotlin.contracts.contract
            @OptIn(ExperimentalContracts::class)
            fun CharSequence?.isNullOrEmpty(): Boolean {
                contract { returns(false) implies (this@isNullOrEmpty != null) }
                return this == null
            }
            @OptIn(ExperimentalContracts::class)
            fun CharSequence?.isNullOrBlank(): Boolean {
                contract { returns(false) implies (this@isNullOrBlank != null) }
                return this == null
            }
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringNullableQueriesDeclaration", inputs: [input],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
