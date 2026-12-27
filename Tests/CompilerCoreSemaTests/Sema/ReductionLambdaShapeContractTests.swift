@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ReductionLambdaShapeContractTests {
    @Test(arguments: ["reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"])
    func canonicalSequenceBootstrapPreservesIndexedAndNullableShapes(member: String) throws {
        let indexed = member.contains("Indexed")
        let nullable = member.hasSuffix("OrNull")
        let parameters = indexed ? "i, acc, value" : "acc, value"
        let body = indexed ? "i + acc + value" : "acc + value"
        let ctx = try semaContext(from: """
        fun probe(xs: kotlin.sequences.Sequence<Int>): Int\(nullable ? "?" : "") =
            xs.\(member) { \(parameters) -> \(body) }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return name == ctx.interner.intern(member)
        })
        let expected = nullable ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
        #expect(sema.bindings.exprType(for: call) == expected)
        guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call) else {
            Issue.record("Expected reduction call")
            return
        }
        let lambda = try #require(args.first?.expr)
        let lambdaType = try #require(sema.bindings.exprType(for: lambda))
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected reduction lambda function type")
            return
        }
        #expect(function.params == Array(repeating: sema.types.intType, count: indexed ? 3 : 2))
        #expect(function.returnType == sema.types.intType)
    }
}
