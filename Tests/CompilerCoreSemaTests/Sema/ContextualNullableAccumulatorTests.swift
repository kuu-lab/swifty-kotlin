#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ContextualNullableAccumulatorTests {
    private static let declarations = """
    class Entry<T>(val value: T)
    fun <T, R> Entry<T>.accumulate(seed: R, step: (R, T) -> R): R = step(seed, value)
    """

    @Test
    func nullableExpectedResultContextualizesGenericLambdaInputs() throws {
        let source = """
        \(Self.declarations)
        fun run(): Int? = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }
        fun implicit(): String? = accept(null) { it ?: "empty" }
        fun <R> accept(seed: R, step: (R) -> R): R = step(seed)
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputTypes: [[TypeID]] = ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case .lambdaLiteral = ast.arena.expr(id),
                  let type = sema.bindings.exprType(for: id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else { return nil }
            return function.params
        }
        #expect(inputTypes.contains([sema.types.makeNullable(sema.types.intType), sema.types.intType]))
        #expect(inputTypes.contains([sema.types.makeNullable(sema.types.stringType)]))
    }

    @Test
    func incompatibleAccumulatorContextsStillRejectNullSeed() throws {
        for (declaration, diagnostic) in [
            ("fun run() = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0469"),
            ("fun run(): Int = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0469"),
            ("fun run(): Any? = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0002"),
        ] {
            _ = try semaContext(
                from: [Self.declarations + "\n" + declaration],
                expecting: [.anySeverity(diagnostic, atLeast: true)],
                includeStdlib: false
            )
        }
    }
}
#endif
