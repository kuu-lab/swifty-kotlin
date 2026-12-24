import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringBooleanDeclarationTests {
    @Test
    func missingToBooleanDeclarationIsDiagnosed() throws {
        let context = try analyze("fun test(s: String): Boolean = s.toBoolean()", declared: false)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func nullableAndSafeCallsUseDeclaredBooleanExtension() throws {
        let context = try analyze("""
        fun plain(s: String): Boolean = s.toBoolean()
        fun nullable(s: String?): Boolean = s.toBoolean()
        fun safe(s: String?): Boolean? = s?.toBoolean()
        """, declared: true)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var calls = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "toBoolean" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", "toBoolean"])
                calls += 1
            default:
                continue
            }
        }
        #expect(calls == 3)
    }

    private func analyze(_ source: String, declared: Bool) throws -> CompilationContext {
        let manager = SourceManager()
        let input = "string-boolean-declaration.kt"
        _ = manager.addFile(path: input, contents: Data(source.utf8))
        if declared {
            _ = manager.addFile(path: "__bundled_kotlin/text/BooleanFixture.kt", contents: Data("""
            package kotlin.text
            fun String?.toBoolean(): Boolean = false
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringBooleanDeclaration", inputs: [input],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}
