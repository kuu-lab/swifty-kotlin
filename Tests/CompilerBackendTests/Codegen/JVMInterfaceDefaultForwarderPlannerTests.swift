@testable import CompilerCore
import Testing

struct JVMInterfaceDefaultForwarderPlannerTests {
    @Test
    func rootsPreserveOrderAndOmitStrictSupertypes() {
        let base = SymbolID(rawValue: 3)
        let left = SymbolID(rawValue: 5)
        let right = SymbolID(rawValue: 8)
        let independent = SymbolID(rawValue: 13)
        let selection = LeanParser.mostSpecificInterfaceDefaults([base, left, right, independent]) { child, parent in
            child == parent || (parent == base && (child == left || child == right))
        }
        #expect(selection == [left, right, independent])
    }

    @Test
    func selectionsMatchOrderedForwarderPolicy() throws {
        let base = SymbolID(rawValue: 1)
        let child = SymbolID(rawValue: 2)
        let other = SymbolID(rawValue: 3)
        let candidateOrigins = [child, other]
        let declarations: [SymbolID?] = [nil, base, child]
        let existingPrivate: [[Bool]] = [[], [true], [false], [true, false]]
        typealias Group = LeanParser.InterfaceDefaultGroup
        typealias Candidate = LeanParser.InterfaceDefaultCandidate
        typealias Dispatch = LeanParser.InterfaceDefaultDispatch

        let candidates = candidateOrigins.flatMap { origin in
            declarations.flatMap { declaration in
                [
                    Candidate(origin: origin, declaration: declaration, isSource: true, isAbstract: false, isShadowed: false, hasLegacyDefault: false),
                    Candidate(origin: origin, declaration: declaration, isSource: true, isAbstract: true, isShadowed: false, hasLegacyDefault: false),
                    Candidate(origin: origin, declaration: declaration, isSource: false, isAbstract: false, isShadowed: true, hasLegacyDefault: true),
                    Candidate(origin: origin, declaration: declaration, isSource: false, isAbstract: false, isShadowed: false, hasLegacyDefault: true),
                    Candidate(origin: origin, declaration: declaration, isSource: false, isAbstract: false, isShadowed: false, hasLegacyDefault: false),
                ]
            }
        }
        let groups: [Group] = candidates.flatMap { first in
            candidates.map { second in
                Group(hasInheritedClassMethod: false, existingPrivate: [], candidates: [first, second])
            }
        } + [false, true].flatMap { inherited in
            existingPrivate.map { flags in
                Group(hasInheritedClassMethod: inherited, existingPrivate: flags, candidates: [candidates[0]])
            }
        } + [Group(hasInheritedClassMethod: false, existingPrivate: [], candidates: [])]

        func isSubtype(_ lhs: SymbolID, _ rhs: SymbolID) -> Bool {
            lhs == rhs || (lhs == child && rhs == base)
        }

        let selections = try #require(LeanParser.interfaceDefaultForwarderSelections(groups) { declaration in
            declaration == child ? [base] : []
        })
        try #require(selections.count == groups.count)
        for (group, actual) in zip(groups, selections) {
            let eligible = group.candidates.indices.filter { index in
                let candidate = group.candidates[index]
                return candidate.isSource ? !candidate.isAbstract : !candidate.isShadowed
            }
            let winningIndex = eligible.reduce(nil as Int?) { priorIndex, index in
                guard let priorIndex else { return index }
                let candidate = group.candidates[index]
                let prior = group.candidates[priorIndex]
                if let owner = candidate.declaration, let priorOwner = prior.declaration {
                    return owner != priorOwner && isSubtype(owner, priorOwner) ? index : priorIndex
                }
                return isSubtype(candidate.origin, prior.origin) ? index : priorIndex
            }
            guard !group.hasInheritedClassMethod, !group.existingPrivate.contains(false), let winningIndex else {
                #expect(actual == nil)
                continue
            }
            let winner = group.candidates[winningIndex]
            let dispatch: Dispatch = winner.isSource ? .source : (winner.hasLegacyDefault ? .foreignLegacy : .foreignSpecial)
            #expect(actual?.index == winningIndex)
            #expect(actual?.dispatch == dispatch)
        }
    }
}
