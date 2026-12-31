@testable import CompilerCore
import Testing

@Suite
struct NormalCompletionQueryTests {
    private typealias Query = LeanParser.CompletionQuery

    @Test
    func nestedQueriesReturnToTheRightCaller() {
        var outer: [Query] = []
        var inner: [Query] = []
        var indices: [Int] = []
        let completes = LeanParser.normalCompletion(.whenExpr, inlined: true, count: 4) { query, index in
            outer.append(query)
            switch query {
            case .primary, .isExhaustive:
                return true
            case .alternative:
                indices.append(index)
                return LeanParser.normalCompletion(.returnExpr, inlined: true) { nested, _ in
                    inner.append(nested)
                    return nested == .returnsThroughLambda ? index == 0 : nested == .hasLambdaReturnTarget
                }
            default:
                Issue.record("Unexpected outer query")
                return false
            }
        }
        #expect(completes)
        #expect(outer == [.primary, .isExhaustive, .alternative, .alternative])
        #expect(indices == [0, 1])
        #expect(inner == [.returnsThroughLambda, .returnsThroughLambda, .hasLambdaReturnTarget])
    }

    @Test
    func nothingAndTerminatingFinallyStopBeforeChildQueries() {
        var trace: [Query] = []
        let nothing = LeanParser.normalCompletion(.call, count: 2) { query, _ in
            trace.append(query)
            return query == .isNothing
        }
        #expect(!nothing)
        #expect(trace == [.isNothing])

        trace.removeAll()
        let terminating = LeanParser.normalCompletion(.tryExpr, inlined: true, count: 3) { query, _ in
            trace.append(query)
            return false
        }
        #expect(!terminating)
        #expect(trace == [.finallyBody])
    }

    @Test
    func inlineBodiesAreQueriedOnlyAfterAllArgumentsComplete() {
        var trace: [Query] = []
        var indices: [Int] = []
        let completes = LeanParser.normalCompletion(.call, count: 3) { query, index in
            trace.append(query)
            if query == .alternative || query == .inlineBodyCompletes { indices.append(index) }
            return query != .isNothing && !(query == .inlineBodyCompletes && index == 1)
        }
        #expect(!completes)
        #expect(trace == [
            .isNothing, .primary, .alternative, .alternative, .alternative,
            .hasInlineSignature, .inlineBodyCompletes, .inlineBodyCompletes,
        ])
        #expect(indices == [0, 1, 2, 0, 1])
    }
}
