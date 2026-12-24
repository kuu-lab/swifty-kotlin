import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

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
