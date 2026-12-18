#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

@Suite
struct DeclarationInvalidationLeanTests {
    private func unit(_ id: String, _ signatureHash: String, _ bodyHash: String,
                      references: Set<String> = []) -> DeclarationUnit {
        DeclarationUnit(id: id, signatureHash: signatureHash, bodyHash: bodyHash, references: references)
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
