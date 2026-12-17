#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct DeclarationCacheKeyLeanTests {
    private func main(_ references: Set<String>) -> DeclarationUnit {
        DeclarationUnit(id: "main", signatureHash: "s", bodyHash: "b", references: references)
    }

    @Test
    func missingAndLeafDeclarations() {
        let graph = DeclarationDependencyGraph(units: [main([])])
        #expect(graph.cacheKey(for: "missing", environment: "dev") == nil)
        #expect(graph.cacheKey(for: "main", environment: "dev") ==
            "2de56aed55d4588a9f30d1a4068e1d1f1204f181048fe45707e7f3b22b0c1bda")
    }

    @Test
    func dependencyOrderAndExternalMarker() {
        let a = DeclarationUnit(id: "A", signatureHash: "x", bodyHash: "ignored", references: [])
        let z = DeclarationUnit(id: "z", signatureHash: "", bodyHash: "ignored", references: [])
        let first = DeclarationDependencyGraph(units: [main(["z", "A", "abc"]), a, z])
        let second = DeclarationDependencyGraph(units: [z, a, main(["abc", "A", "z"])])
        let expected = "230a5e30cdf12688a1f03092ba54ccb2e5fcf436460e59689adcc41085a37602"
        #expect(first.cacheKey(for: "main", environment: "dev") == expected)
        #expect(second.cacheKey(for: "main", environment: "dev") == expected)
    }

    @Test
    func longKeyMaterialCrossesPackedInputCapacity() {
        let hash = String(repeating: "f", count: 64)
        let graph = DeclarationDependencyGraph(units: [
            main(["dep"]), DeclarationUnit(id: "dep", signatureHash: hash, bodyHash: "", references: []),
        ])
        let environment = String(repeating: "環", count: 256)
        let key = graph.cacheKey(for: "main", environment: environment)
        #expect(key == ContentAddressedStore.makeKey(parts: ["decl-v1", environment, "main", "s", "b", "dep=\(hash)"]))
    }

    @Test
    func largeExternalSetHasEnoughOutputSpace() {
        let names = Set((0 ..< 1024).map { "dep\($0)" })
        let graph = DeclarationDependencyGraph(units: [main(names)])
        #expect(graph.cacheKey(for: "main", environment: "dev") ==
            "1a2e883b9af4a7d9c19208f5a04a6f2958084da1039869da2e3b2330c6a17726")
    }

    @Test
    func swiftOrderingWithOriginalReferenceSpelling() {
        // Swift compares decomposed é after z and resolves it to composed é,
        // but the key includes the three bytes of the original reference.
        let accent = DeclarationUnit(id: "é", signatureHash: "x", bodyHash: "ignored", references: [])
        let graph = DeclarationDependencyGraph(units: [accent, main(["e\u{301}", "z"])])
        #expect(graph.cacheKey(for: "main", environment: "dev") ==
            "9be8b3334c6d8874b694e3b73db66767465b102f43a0458fa73abde9b13e9e63")
    }
}
#endif
