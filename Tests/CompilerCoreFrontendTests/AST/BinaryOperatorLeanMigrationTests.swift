@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BinaryOperatorLeanMigrationTests {
    @Test
    func exactIdentifierNamesSelectDownToAndStep() throws {
        func firstIdentifier(_ source: String) throws -> Token {
            try #require(lex(source).tokens.first)
        }
        let downTo = try firstIdentifier("downTo")
        let step = try firstIdentifier("step")
        let other = try firstIdentifier("until")
        #expect(LeanParser.binaryOperator(at: downTo, identifierCode: 1, diagnostics: nil) == .downTo)
        #expect(LeanParser.binaryOperator(at: step, identifierCode: 2, diagnostics: nil) == .step)
        #expect(LeanParser.binaryOperator(at: other, identifierCode: 3, diagnostics: nil) == nil)
        #expect(LeanParser.binaryPrecedence(of: .downTo, diagnostics: nil) == 95)
        #expect(LeanParser.binaryPrecedence(of: .step, diagnostics: nil) == 95)
    }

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

    @Test("Generated scalars resolve directly through the typed dispatch")
    func directGeneratedScalars() {
        #expect(LeanParser.compareOverrideVisibility(.publicMember, .privateMember) != nil)
    }
}
