@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IterableFactoryNamedArgumentTests {
    @Test(arguments: [
        "Iterable(iterator = { listOf(1).iterator() })",
        "Iterable({ listOf(1).iterator() })",
        "Iterable { listOf(1).iterator() }",
    ])
    func factoryResolvesToCanonicalSourceWithKotlinParameterName(expression: String) throws {
        let ctx = try semaContext(from: "fun probe(): Iterable<Int> = \(expression)")
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == KnownCompilerNames(interner: ctx.interner).iterable
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = binding.chosenCallee
        let symbol = try #require(sema.symbols.symbol(chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        let file = try #require(sema.symbols.sourceFileID(for: chosen))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/Iterable.kt")
        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.flags.contains(.inlineFunction))
        #expect(sema.symbols.externalLinkName(for: chosen) == nil)
        #expect(signature.valueParameterAllowsNonLocalReturn == [false])
        #expect(signature.valueParameterSymbols.compactMap {
            sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) }
        } == ["iterator"])

        let declarations = sema.symbols.lookupAll(fqName: [
            "kotlin", "collections", "Iterable",
        ].map(ctx.interner.intern))
        #expect(declarations.filter { sema.symbols.symbol($0)?.kind == .function } == [chosen])
        #expect(declarations.filter { sema.symbols.symbol($0)?.kind == .interface }.count == 1)
    }
}
