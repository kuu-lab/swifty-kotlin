@testable import CompilerCore
import Testing

@Suite
struct NormalCompletionLeanTests {
    private struct Probe: Equatable {
        let query: LeanParser.CompletionQuery
        let index: Int
        let answer: Bool

        init(_ query: LeanParser.CompletionQuery, _ answer: Bool, index: Int = 0) {
            self.query = query
            self.index = index
            self.answer = answer
        }
    }

    private func check(
        _ shape: LeanParser.CompletionShape, inlined: Bool = false, count: Int = 0,
        _ expected: Bool, _ probes: [Probe], sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        var visited: [Probe] = []
        let actual = LeanParser.normalCompletion(shape, inlined: inlined, count: count) { query, index in
            let answer = probes.first { $0.query == query && $0.index == index }?.answer ?? false
            visited.append(Probe(query, answer, index: index))
            return answer
        }
        #expect(actual == expected, sourceLocation: sourceLocation)
        #expect(visited == probes, sourceLocation: sourceLocation)
    }

    @Test func ifChecksConditionBeforeSelectingAnAlternative() {
        check(.ifExpr, false, [.init(.isNothing, false), .init(.primary, false)])
        check(.ifExpr, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.secondary, true),
        ])
        check(.ifExpr, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.secondary, false), .init(.tail, true),
        ])
    }

    @Test func whenChecksExhaustivenessOnlyAfterItsSubject() {
        check(.whenExpr, count: 3, false, [.init(.isNothing, false), .init(.primary, false)])
        check(.whenExpr, count: 3, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.isExhaustive, false),
        ])
        check(.whenExpr, count: 3, true, [
            .init(.isNothing, false), .init(.primary, true), .init(.isExhaustive, true),
            .init(.alternative, false), .init(.alternative, true, index: 1),
        ])
        check(.whenExpr, count: 1, false, [
            .init(.isNothing, false), .init(.primary, true), .init(.isExhaustive, true),
            .init(.alternative, false), .init(.tail, false),
        ])
    }

    @Test func finallyCanSkipTheTryBodyAndAllCatches() {
        check(.tryExpr, count: 3, false, [.init(.isNothing, false), .init(.finallyBody, false)])
        check(.tryExpr, count: 3, true, [
            .init(.isNothing, false), .init(.finallyBody, true), .init(.primary, true),
        ])
        check(.tryExpr, inlined: true, count: 3, true, [
            .init(.finallyBody, true), .init(.primary, false), .init(.alternative, true),
        ])
    }

    @Test func inlineReturnsSkipIrrelevantTypeAndBlockQueries() {
        check(.returnExpr, inlined: true, false, [.init(.returnsThroughLambda, true)])
        check(.returnExpr, inlined: true, true, [
            .init(.returnsThroughLambda, false), .init(.hasLambdaReturnTarget, true),
        ])
        check(.returnExpr, inlined: true, false, [
            .init(.returnsThroughLambda, false), .init(.hasLambdaReturnTarget, false), .init(.isNothing, true),
        ])
        check(.block, inlined: true, count: 3, true, [.init(.directBlockReturn, true)])
        check(.block, inlined: true, count: 3, true, [
            .init(.directBlockReturn, false), .init(.containsBlockReturn, false), .init(.alternative, true),
            .init(.directBlockReturn, false, index: 1), .init(.containsBlockReturn, true, index: 1),
        ])
        check(.block, inlined: true, count: 3, false, [
            .init(.directBlockReturn, false), .init(.containsBlockReturn, false), .init(.alternative, false),
        ])
        check(.block, count: 1, true, [
            .init(.isNothing, false), .init(.alternative, true), .init(.tail, true),
        ])
    }

    @Test func callInspectsInlineBodiesOnlyAfterItsArgumentsComplete() {
        check(.call, count: 2, false, [
            .init(.isNothing, false), .init(.primary, true),
            .init(.alternative, true), .init(.alternative, false, index: 1),
        ])
        check(.call, count: 3, false, [
            .init(.isNothing, false), .init(.primary, true),
            .init(.alternative, true), .init(.alternative, true, index: 1), .init(.alternative, true, index: 2),
            .init(.hasInlineSignature, true), .init(.inlineBodyCompletes, false),
        ])
    }

    @Test func guardedIndexingSkipsIndicesAndAssignmentValue() {
        check(.indexed, count: 2, true, [
            .init(.isNothing, false), .init(.guardedReceiver, true), .init(.primary, true),
        ])
        check(.indexed, count: 2, false, [
            .init(.isNothing, false), .init(.guardedReceiver, false), .init(.primary, true),
            .init(.alternative, false),
        ])
    }
}
