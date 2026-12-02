#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ExpressionParserDepthTests {

    @Test("Deeply nested parenthesized expressions report a diagnostic")
    func testDeeplyNestedParenthesizedExpressionReportsDepthDiagnostic() throws {
        let expression = makeParenthesizedExpression(
            depth: BuildASTPhase.ExpressionParser.maxRecursionDepth + 1
        )
        let (_, ctx) = try buildASTModule(from: "fun make() = \(expression)", includeStdlib: false)

        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-0012", severity: .error).count == 1)
    }

    @Test("Parenthesized expressions below the recursion limit still parse")
    func testParenthesizedExpressionBelowDepthLimitParses() throws {
        let expression = makeParenthesizedExpression(
            depth: (BuildASTPhase.ExpressionParser.maxRecursionDepth / 3) - 1
        )
        let (ast, ctx) = try buildASTModule(from: "fun make() = \(expression)", includeStdlib: false)

        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")

        let function = try #require(firstFunDecl(named: "make", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case .intLiteral(1, _) = ast.arena.expr(body) else {
            Issue.record("Expected make to retain its expression body")
            return
        }
    }

    @Test("Nested anonymous object constructor arguments share expression recursion depth")
    func testNestedObjectSupertypeArgumentsReportDepthDiagnostic() throws {
        var expression = "null"
        for _ in 0..<(BuildASTPhase.ExpressionParser.maxRecursionDepth + 8) {
            expression = "object : Box(\(expression)) {}"
        }
        let (_, ctx) = try buildASTModule(from: """
        open class Box(val child: Box?)
        fun make() = \(expression)
        """, includeStdlib: false)

        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-0012", severity: .error).count == 1)
    }

    private func makeParenthesizedExpression(depth: Int) -> String {
        String(repeating: "(", count: depth) + "1" + String(repeating: ")", count: depth)
    }
}
#endif
