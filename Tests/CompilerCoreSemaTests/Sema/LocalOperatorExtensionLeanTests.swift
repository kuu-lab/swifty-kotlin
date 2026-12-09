@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalOperatorExtensionLeanTests {
    private func indexedAccessTypes(in ctx: CompilationContext) throws -> [TypeID] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        return ast.arena.exprs.enumerated().compactMap { index, expression in
            guard case .indexedAccess = expression else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
    }

    @Test
    func localExtensionOperatorIsAccepted() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Key
        fun probe(slots: Slots, key: Key) {
            operator fun Slots.get(index: Key): Int = 1
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.intType])
    }

    @Test
    func inapplicableLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class InnerKey
        class OuterKey
        operator fun Slots.get(index: OuterKey): Boolean = true
        fun probe(slots: Slots, inner: InnerKey, outer: OuterKey) {
            operator fun Slots.get(index: InnerKey): Int = 1
            val fromLocal = slots[inner]
            val fromOuter = slots[outer]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.intType, sema.types.booleanType])
    }

    @Test
    func receiverMismatchedLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Other
        class Key
        operator fun Slots.get(index: Key): Boolean = true
        fun probe(slots: Slots, key: Key) {
            operator fun Other.get(index: Key): Int = 2
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.booleanType])
    }

    @Test
    func hiddenLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Key
        operator fun Slots.get(index: Key): Boolean = true
        fun probe(slots: Slots, key: Key) {
            @Deprecated("hidden", level = DeprecationLevel.HIDDEN)
            operator fun Slots.get(index: Key): Int = 2
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.booleanType])
    }

    @Test
    func cheapFactsShortCircuitInOrderAndProbeOnlyWithCall() {
        typealias Fact = LeanParser.LocalOperatorExtensionFact
        let cheapFacts: [(Fact, Bool)] = [
            (.hasLocalBinding, true),
            (.hasSymbol, true),
            (.isFunction, true),
            (.isLocalFunction, true),
            (.isOperatorFunction, true),
            (.hasSignature, true),
            (.hasDeclaredReceiver, true),
            (.declaresExtensionReceiver, true),
            (.isHidden, false),
            (.isAccessible, true),
            (.isReplacedExpect, false),
            (.receiverMatches, true),
        ]
        for hasCall in [false, true] {
            for mask in 0..<(1 << 13) {
                let firstFailure = cheapFacts.firstIndex { fact, expected in
                    (mask & (1 << fact.rawValue) != 0) != expected
                }
                let visitedCheapCount = firstFailure.map { $0 + 1 } ?? cheapFacts.count
                var expectedQueries = cheapFacts.prefix(visitedCheapCount).map(\.0)
                if firstFailure == nil, hasCall {
                    expectedQueries.append(.isViable)
                }
                let viable = mask & (1 << Fact.isViable.rawValue) != 0
                let shouldAccept = firstFailure == nil && (!hasCall || viable)
                var queries: [Fact] = []
                let positions = LeanParser.localOperatorExtensionSelection(
                    candidateCount: 1,
                    receiverIsError: false,
                    hasCall: hasCall
                ) { candidate, fact in
                    queries.append(fact)
                    return candidate == 0 && mask & (1 << fact.rawValue) != 0
                }
                #expect(positions == (shouldAccept ? [0] : []))
                #expect(queries == expectedQueries)
            }
        }
    }

    @Test(arguments: [
        LeanParser.LocalOperatorExtensionFact.isHidden,
        .isAccessible,
        .isReplacedExpect,
    ])
    func staticIneligibilityRejectsBeforeProbe(fact: LeanParser.LocalOperatorExtensionFact) {
        typealias Fact = LeanParser.LocalOperatorExtensionFact
        var queries: [Fact] = []
        let positions = LeanParser.localOperatorExtensionSelection(
            candidateCount: 1,
            receiverIsError: false,
            hasCall: true
        ) { _, queriedFact in
            queries.append(queriedFact)
            if queriedFact == fact {
                return fact == .isHidden || fact == .isReplacedExpect
            }
            switch queriedFact {
            case .isHidden, .isReplacedExpect:
                return false
            default:
                return true
            }
        }
        #expect(positions == [])
        #expect(!queries.contains(.isViable))
    }

    @Test
    func selectionPreservesCandidateOrderAndErrorReceiverSkipsLookup() {
        typealias Fact = LeanParser.LocalOperatorExtensionFact
        var firstQueries: [Int] = []
        let positions = LeanParser.localOperatorExtensionSelection(
            candidateCount: 5,
            receiverIsError: false,
            hasCall: true
        ) { candidate, fact in
            if fact == .hasLocalBinding {
                firstQueries.append(candidate)
            }
            switch fact {
            case .isFunction:
                return candidate == 1 || candidate == 3
            case .isHidden, .isReplacedExpect:
                return false
            default:
                return true
            }
        }
        #expect(positions == [1, 3])
        #expect(firstQueries == [0, 1, 2, 3, 4])

        var errorQueries: [(Int, Fact)] = []
        let errorPositions = LeanParser.localOperatorExtensionSelection(
            candidateCount: 5,
            receiverIsError: true,
            hasCall: true
        ) { candidate, fact in
            errorQueries.append((candidate, fact))
            return true
        }
        #expect(errorPositions == [])
        #expect(errorQueries.isEmpty)
    }
}
