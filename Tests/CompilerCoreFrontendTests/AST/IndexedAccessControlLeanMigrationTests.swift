@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IndexedAccessControlLeanMigrationTests {
    @Test
    func controlMatchesLegacyLoopForEveryFactCombination() {
        for stage in [LeanIndexedAccessStage.start, .afterExpression, .afterComma, .finish] {
            for bits in 0..<16 {
                let atClose = bits & 1 != 0
                let atComma = bits & 2 != 0
                let parsed = bits & 4 != 0
                let hasIndices = bits & 8 != 0
                let result = LeanParser.indexedAccessStep(
                    stage: stage, atClose: atClose, atComma: atComma,
                    parseSucceeded: parsed, hasIndices: hasIndices,
                    diagnostics: nil, range: nil
                )
                let expected = legacyStep(
                    stage: stage, atClose: atClose, atComma: atComma,
                    parseSucceeded: parsed, hasIndices: hasIndices
                )
                #expect(result?.0 == expected.0)
                #expect(result?.1 == expected.1)
            }
        }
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

    private func legacyStep(
        stage: LeanIndexedAccessStage,
        atClose: Bool, atComma: Bool, parseSucceeded: Bool, hasIndices: Bool
    ) -> (LeanIndexedAccessAction, LeanIndexedAccessStage) {
        switch stage {
        case .start:
            atClose ? (.finish, .finish) : (.parseExpression, .afterExpression)
        case .afterExpression:
            if !parseSucceeded { (.finish, .finish) }
            else if atComma { (.consumeComma, .afterComma) }
            else { (.finish, .finish) }
        case .afterComma:
            (.parseExpression, .afterExpression)
        case .finish:
            hasIndices ? (.accept, .done) : (.reject, .done)
        case .done:
            (.invalid, .done)
        }
    }
}
