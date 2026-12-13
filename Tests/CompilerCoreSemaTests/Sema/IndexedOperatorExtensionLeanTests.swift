@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IndexedOperatorExtensionLeanTests {
    @Test
    func firstNonemptyTierAndDispatchGroupStopLookup() {
        let diagnostics = DiagnosticEngine()
        for mask in 0..<32 {
            let first = (0..<5).first { mask & (1 << $0) != 0 }
            var lookups: [Int] = []
            let found = LeanParser.indexedOperatorExtension(.tiers, diagnostics: diagnostics, range: nil) { index in
                lookups.append(index)
                return mask & (1 << index) != 0
            }
            #expect(found == (first != nil))
            #expect(lookups == Array(0...(first ?? 4)))
        }
        for first in 0...4 {
            var lookups: [Int] = []
            let found = LeanParser.indexedOperatorExtension(
                .memberGroups, argument: 4, diagnostics: diagnostics, range: nil
            ) { index in
                lookups.append(index)
                return index == first
            }
            #expect(found == (first < 4))
            #expect(lookups == Array(0...min(first, 3)))
        }
        #expect(!diagnostics.hasError)
    }

    @Test
    func eligibilityProbesOnlyApplicableCandidatesWithCalls() {
        typealias Fact = LeanParser.IndexedExtensionFact
        let diagnostics = DiagnosticEngine()
        let shared: [(Fact, Bool)] = [
            (.declaresReceiver, true), (.isHidden, false), (.isAccessible, true),
            (.isReplacedExpect, false), (.receiverMatches, true),
        ]
        for mode: LeanParser.IndexedExtensionMode in [.ordinaryCandidate, .memberCandidate, .syntheticCandidate] {
            for hasCall in [false, true] {
                var checks: [(Fact, Bool)] = []
                if mode == .syntheticCandidate {
                    checks += [(.isSynthetic, true), (.isImported, false), (.hasPropertyParent, false)]
                }
                checks.append((.isOperatorFunction, true))
                if mode == .memberCandidate {
                    checks.append((.hasMemberOwner, true))
                }
                checks += shared
                if mode == .memberCandidate {
                    checks.append((.isDslBlocked, false))
                } else if hasCall {
                    checks.append((.isViable, true))
                }

                for mask in 0..<(1 << 12) {
                    let firstFailure = checks.firstIndex { fact, expected in
                        (mask & (1 << fact.rawValue) != 0) != expected
                    }
                    let visited = checks.prefix(firstFailure.map { $0 + 1 } ?? checks.count)
                    var lookups: [Int] = []
                    let accepted = LeanParser.indexedOperatorExtension(
                        mode, argument: hasCall ? 1 : 0, diagnostics: diagnostics, range: nil
                    ) { fact in
                        lookups.append(fact)
                        return mask & (1 << fact) != 0
                    }
                    #expect(accepted == (firstFailure == nil))
                    #expect(lookups == visited.map { $0.0.rawValue })
                }
            }
        }
        #expect(!diagnostics.hasError)
    }

    @Test
    func indexedReadKeepsLocalAndApplicableDispatchReceiverPriority() throws {
        let ctx = try semaContext(from: """
        class Slots
        class OuterKey
        class InnerKey

        fun <T, R> inScope(receiver: T, body: T.() -> R): R = receiver.body()
        operator fun Slots.get(index: OuterKey): Boolean = true

        class Inner {
            operator fun Slots.get(index: InnerKey): Int = 1
        }

        class Outer {
            operator fun Slots.get(index: OuterKey): Long = 1L
            operator fun Slots.set(index: OuterKey, value: Int) {}

            fun read(slots: Slots, outer: OuterKey, inner: InnerKey, scope: Inner) {
                inScope(scope) {
                    val fromOuter = slots[outer]
                    val fromInner = slots[inner]
                    slots[outer] = 1
                    operator fun Slots.get(index: InnerKey): Char = 'a'
                    val fromLocal = slots[inner]
                }
            }
        }

        fun readScoped(slots: Slots, key: OuterKey) = slots[key]
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let readTypes = ast.arena.exprs.enumerated().compactMap { index, expression -> TypeID? in
            guard case .indexedAccess = expression else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
        #expect(readTypes == [
            sema.types.longType, sema.types.intType, sema.types.charType, sema.types.booleanType,
        ])
        let set = try #require(firstExprID(in: ast) { _, expression in
            if case .indexedAssign = expression { return true }
            return false
        })
        let setter = try #require(sema.bindings.callBinding(for: set)?.chosenCallee)
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: setter))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Outer"))
    }
}
