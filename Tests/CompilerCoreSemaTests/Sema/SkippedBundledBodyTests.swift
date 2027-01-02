#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SkippedBundledBodyTests {
    @Test
    func userErrorsAreStillReported() throws {
        let ctx = try semaContext(
            from: "fun broken() { val value: Int = \"text\" }",
            expecting: [.error("KSWIFTK-SEMA-0468")],
            includeStdlib: true
        )
        let sema = try #require(ctx.sema)
        #expect(!sema.skippedBundledBodies.isEmpty)
    }

    @Test
    func userDeclarationsResolveLikeTheFullCheck() throws {
        let source = """
        package probe
        class Box(val values: List<String>)
        fun List<String>.sum(): String = "sum:" + size
        fun ownSum(box: Box): String = box.values.sum()
        fun intSum(): Int = listOf(1, 2).sum()
        fun mapped(): List<Int> = listOf("a").map { it.length }
        fun built(): List<Int> = buildList { add(1) }
        fun joined(): String = listOf(1).joinToString()
        fun guarded(value: String?): Int {
            require(value != null)
            return value.length
        }
        fun scoped(): Int {
            val result: Int
            run { result = 1 }
            return result
        }
        fun cast(value: Any): List<Int> = value as List<Int>
        """
        let expected: [ExpectedDiagnostic] = [.warning("KSWIFTK-SEMA-UNCHECKED-CAST", atLeast: true)]
        let skipping = try semaContext(from: source, expecting: expected, includeStdlib: true)
        let full = try semaContext(
            from: source, expecting: expected, includeStdlib: true, checkBundledBodies: true
        )

        let skippingSema = try #require(skipping.sema)
        let fullSema = try #require(full.sema)
        let fullAST = try #require(full.ast)
        #expect(!skippingSema.skippedBundledBodies.isEmpty)
        #expect(fullSema.skippedBundledBodies.isEmpty)
        #expect(fullAST.uncheckedBodyRanges.isEmpty)
        let fullCalls = try userCalls(in: full)
        #expect(!fullCalls.isEmpty)
        let skippingCalls = try userCalls(in: skipping)
        #expect(skippingCalls == fullCalls)
        #expect(userMessages(in: skipping) == userMessages(in: full))
    }

    @Test
    func searchingIntoAnUncheckedBodyRecordsAnIssue() throws {
        let ctx = try semaContext(from: "fun main() {}", includeStdlib: true)
        let ast = try #require(ctx.ast)
        withKnownIssue {
            _ = firstExprID(in: ast) { exprID, _ in !exprsInUncheckedBodies([exprID], in: ast).isEmpty }
        }
        #expect(throws: CompilerPipelineError.self) {
            try BuildKIRPhase().run(ctx)
        }
    }

    private func userMessages(in ctx: CompilationContext) -> [String] {
        ctx.diagnostics.diagnostics.compactMap { diagnostic in
            guard let range = diagnostic.primaryRange, isUserSourceRange(range, in: ctx) else { return nil }
            return "\(diagnostic.code) \(range.start.offset) \(diagnostic.message)"
        }
    }

    private func userCalls(in ctx: CompilationContext) throws -> [Int32: String] {
        let sema = try #require(ctx.sema)
        var calls: [Int32: String] = [:]
        for (expr, binding) in sema.bindings.callBindings where isUserSourceExpr(expr, in: ctx) {
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            let declaration = symbol.declSite.map { "\(ctx.sourceManager.origin(of: $0.start.file)?.isBundledStdlib == true ? ctx.sourceManager.path(of: $0.start.file) : "user")@\($0.start.offset)" }
            let type = sema.bindings.exprTypes[expr].map { sema.types.renderType($0) }
            calls[expr.rawValue] = "\(name) \(declaration ?? "-") \(type ?? "-")"
        }
        return calls
    }
}
#endif
