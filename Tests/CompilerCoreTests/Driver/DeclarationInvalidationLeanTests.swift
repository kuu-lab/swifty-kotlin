#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct DeclarationInvalidationLeanTests {
    private func unit(_ id: String, _ signatureHash: String, _ bodyHash: String,
                      references: Set<String> = []) -> DeclarationUnit {
        DeclarationUnit(id: id, signatureHash: signatureHash, bodyHash: bodyHash, references: references)
    }

    private func expectMatchesLegacy(_ new: DeclarationDependencyGraph, _ old: DeclarationDependencyGraph,
                                     sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        #expect(new.invalidated(since: old) == new.legacyInvalidated(since: old), sourceLocation: sourceLocation)
    }

    @Test
    func leanBridgeReturnsSignatureDependents() throws {
        let input: [UInt64] = [
            2, 3, 2, 2,
            0, 2, 0, 0,
            1, 1, 1, 1, 0,
            0, 0, 0, 0,
            1, 1, 1, 1, 0,
        ]
        let invalidated = try #require(LeanParser.declarationInvalidation(input, outputCapacity: 2))
        #expect(invalidated == [0, 1])
    }

    @Test
    func simultaneousCallerAndCalleeChangesMatchLegacy() {
        let old = DeclarationDependencyGraph(units: [
            unit("a", "as", "ab"),
            unit("b", "bs", "bb", references: ["a"]),
        ])
        let new = DeclarationDependencyGraph(units: [
            unit("a", "as2", "ab2"),
            unit("b", "bs2", "bb2", references: ["a"]),
        ])
        expectMatchesLegacy(new, old)
        #expect(new.invalidated(since: old) == ["a", "b"])
    }

    @Test
    func deletingCallerAndCalleeTogetherMatchesLegacy() {
        let old = DeclarationDependencyGraph(units: [
            unit("a", "as", "ab"),
            unit("b", "bs", "bb", references: ["a"]),
        ])
        let new = DeclarationDependencyGraph()
        expectMatchesLegacy(new, old)
        #expect(new.invalidated(since: old).isEmpty)
    }

    @Test
    func unchangedMiddleDeclarationLimitsThreeLevelPropagation() {
        let old = DeclarationDependencyGraph(units: [
            unit("a", "as", "ab"),
            unit("b", "bs", "bb", references: ["a"]),
            unit("c", "cs", "cb", references: ["b"]),
        ])
        let new = DeclarationDependencyGraph(units: [
            unit("a", "as2", "ab"),
            unit("b", "bs", "bb", references: ["a"]),
            unit("c", "cs", "cb", references: ["b"]),
        ])
        expectMatchesLegacy(new, old)
        #expect(new.invalidated(since: old) == ["a", "b"])
    }

    @Test
    func referenceOnlyChangeMatchesLegacy() {
        let old = DeclarationDependencyGraph(units: [
            unit("a", "as", "ab"),
            unit("b", "bs", "bb", references: ["a"]),
        ])
        let new = DeclarationDependencyGraph(units: [
            unit("a", "as", "ab"),
            unit("b", "bs", "bb", references: []),
        ])
        expectMatchesLegacy(new, old)
        #expect(new.invalidated(since: old) == ["b"])
    }
}

private extension DeclarationDependencyGraph {
    func legacyInvalidated(since previous: DeclarationDependencyGraph) -> Set<String> {
        var dependents: [String: Set<String>] = [:]
        for unit in units.values {
            for reference in unit.references { dependents[reference, default: []].insert(unit.id) }
        }
        // A dependent's *previous* references also matter: a declaration that
        // used to call a removed function must be rebuilt (and now fail Sema).
        var previousDependents: [String: Set<String>] = [:]
        for unit in previous.units.values {
            for reference in unit.references { previousDependents[reference, default: []].insert(unit.id) }
        }

        var result = Set<String>()
        for (id, unit) in units {
            guard let old = previous.units[id] else {
                result.insert(id)
                continue
            }
            if old.bodyHash != unit.bodyHash || old.references != unit.references {
                result.insert(id)
            }
            if old.signatureHash != unit.signatureHash {
                result.insert(id)
                result.formUnion(dependents[id] ?? [])
                result.formUnion(previousDependents[id] ?? [])
            }
        }
        for id in previous.units.keys where units[id] == nil {
            result.formUnion(previousDependents[id] ?? [])
        }
        return result.filter { units[$0] != nil }
    }
}
#endif
