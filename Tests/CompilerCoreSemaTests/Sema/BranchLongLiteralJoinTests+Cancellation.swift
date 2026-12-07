#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BranchLongLiteralJoinTests {
    @Test
    func leanCandidatesRespectTypePairing() {
        #expect(LeanParser.longBranchLiteralCandidates([.int, .nothing, .int, .long, .other], pairedCount: 3) == [0, 2])
        #expect(LeanParser.longBranchLiteralCandidates([.int, .nothing, .int], pairedCount: 3) == [])
        #expect(LeanParser.longBranchLiteralCandidates([.long, .int, .other], pairedCount: 3) == [])
    }

    @Test(arguments: ["other", "\"end\""])
    func ineligibleBranchPreservesEarlierLiteral(ineligible: String) throws {
        let ctx = try semaContext(from: """
            fun joined(flag: Boolean, selector: Int, wide: Long, other: Int): Any {
                val result = when (selector) {
                    0 -> wide
                    1 -> { if (flag) 201 else 202 }
                    else -> \(ineligible)
                }
                return result
            }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for value in [201, 202] {
            let literal = try #require(firstExprID(in: ast) { _, expr in
                if case let .intLiteral(actual, _) = expr { return actual == Int64(value) }
                return false
            })
            #expect(sema.bindings.exprType(for: literal) == sema.types.intType)
        }
    }
}
#endif
