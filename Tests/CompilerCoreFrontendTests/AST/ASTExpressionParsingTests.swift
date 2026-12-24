@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ASTExpressionParsingTests {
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

    @Test
    func modifierKeywordRemainsAvailableAsInfixRHS() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() = 0 or value
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .memberCall(_, callee, _, args, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected the modifier-like identifier to remain a valid infix RHS")
            return
        }
        #expect(ctx.interner.resolve(callee) == "or")
        #expect(args.count == 1)
    }

    @Test
    func indexedAccessParsesSingleAndMultipleIndices() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun single() = values[1]
        fun multiple() = values[row, column]
        fun trailingComma() = values[row,]
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        for (name, count) in [("single", 1), ("multiple", 2), ("trailingComma", 1)] {
            let function = try #require(topLevelFunction(named: name, in: ast, interner: ctx.interner))
            guard case let .expr(body, _) = function.body,
                  case let .indexedAccess(_, indices, _) = ast.arena.expr(body)
            else {
                Issue.record("Expected indexed access for \(name)")
                continue
            }
            #expect(indices.count == count, Comment(rawValue: name))
        }
    }
}
