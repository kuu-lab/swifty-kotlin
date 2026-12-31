@testable import CompilerCore
import Testing

@Suite
struct IndexedExtensionQueryBindingTests {
    @Test
    func searchStopsAtTheFirstNonemptyTierOrMemberGroup() {
        let diagnostics = DiagnosticEngine()
        var tiers: [Int] = []
        let found = LeanParser.indexedOperatorExtension(.tiers, diagnostics: diagnostics, range: nil) { index in
            tiers.append(index)
            return index == 2
        }
        #expect(found)
        #expect(tiers == [0, 1, 2])

        var groups: [Int] = []
        let missing = LeanParser.indexedOperatorExtension(
            .memberGroups, argument: 0, diagnostics: diagnostics, range: nil
        ) { index in
            groups.append(index)
            return true
        }
        #expect(!missing)
        #expect(groups.isEmpty)
        let matched = LeanParser.indexedOperatorExtension(
            .memberGroups, argument: 7, diagnostics: diagnostics, range: nil
        ) { index in
            groups.append(index)
            return index == 1
        }
        #expect(matched)
        #expect(groups == [0, 1])
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func candidateFactsAreBorrowedLazilyInLeanOrder() {
        typealias Fact = LeanParser.IndexedExtensionFact
        let diagnostics = DiagnosticEngine()
        let available: Set<Fact> = [
            .isOperatorFunction, .hasMemberOwner, .declaresReceiver, .isAccessible, .receiverMatches, .isSynthetic,
        ]
        func check(
            _ mode: LeanParser.IndexedExtensionMode, hasCall: Bool = true, facts: Set<Fact>,
            eligible: Bool, expected: [Fact]
        ) {
            var indices: [Int] = []
            let result = LeanParser.indexedOperatorExtension(
                mode, argument: hasCall ? 1 : 0, diagnostics: diagnostics, range: nil
            ) { index in
                indices.append(index)
                return Fact(rawValue: index).map(facts.contains) ?? false
            }
            #expect(result == eligible)
            #expect(indices == expected.map(\.rawValue))
        }

        let receiver: [Fact] = [.declaresReceiver, .isHidden, .isAccessible, .isReplacedExpect, .receiverMatches]
        let ordinary = [Fact.isOperatorFunction] + receiver
        let member = [Fact.isOperatorFunction, .hasMemberOwner] + receiver + [.isDslBlocked]
        check(.ordinaryCandidate, hasCall: false, facts: available, eligible: true, expected: ordinary)
        check(.ordinaryCandidate, facts: available, eligible: false, expected: ordinary + [.isViable])
        check(.memberCandidate, facts: available, eligible: true, expected: member)
        check(.memberCandidate, facts: available.union([.isDslBlocked]), eligible: false, expected: member)
        check(.ordinaryCandidate, facts: available.subtracting([.isAccessible]), eligible: false,
              expected: [.isOperatorFunction, .declaresReceiver, .isHidden, .isAccessible])
        check(.ordinaryCandidate, facts: available.union([.isReplacedExpect]), eligible: false,
              expected: Array(ordinary.dropLast()))
        check(.syntheticCandidate, facts: available.union([.isImported]), eligible: false,
              expected: [.isSynthetic, .isImported])
        check(.syntheticCandidate, facts: available.union([.isViable]), eligible: true,
              expected: [.isSynthetic, .isImported, .hasPropertyParent] + ordinary + [.isViable])
        #expect(diagnostics.diagnostics.isEmpty)
    }
}
