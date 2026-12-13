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
        #expect(new.invalidated(since: old) == ["a", "b"])
    }
}

#endif
