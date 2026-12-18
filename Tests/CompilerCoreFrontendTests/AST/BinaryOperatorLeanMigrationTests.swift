@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BinaryOperatorLeanMigrationTests {

    @Test
    func precedenceAndElvisAssociativityShapeASTs() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun multiplicationWins() = 1 + 2 * 3
        fun elvisChainsRight() = a ?: b ?: c
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let multiplication = try #require(topLevelFunction(named: "multiplicationWins", in: ast, interner: ctx.interner))
        guard case let .expr(multiplicationBody, _) = multiplication.body,
              case let .binary(.add, _, multiplicationRHS, _) = ast.arena.expr(multiplicationBody),
              case let .binary(.multiply, _, _, _) = ast.arena.expr(multiplicationRHS)
        else {
            Issue.record("Expected `*` to bind inside the right operand of `+`")
            return
        }

        let elvis = try #require(topLevelFunction(named: "elvisChainsRight", in: ast, interner: ctx.interner))
        guard case let .expr(elvisBody, _) = elvis.body,
              case let .binary(.elvis, _, elvisRHS, _) = ast.arena.expr(elvisBody),
              case let .binary(.elvis, _, _, _) = ast.arena.expr(elvisRHS)
        else {
            Issue.record("Expected Elvis chaining to remain right associative")
            return
        }
    }

}
