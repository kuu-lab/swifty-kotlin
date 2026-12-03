#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct DependencyRecompilationLeanTests {
    @Test
    func leanBridgeReturnsDependentPositions() throws {
        let input: [UInt64] = [
            2, 1, 1, 1, 2,
            0,
            0, 1,
            1, 0, 0, 0, 0,
            0, 1, 0, 0, 0,
        ]
        let positions = try #require(LeanParser.dependencyRecompilation(input, outputCapacity: 2))
        #expect(positions == [0, 1])
    }

    @Test
    func cyclicGraphMatchesLegacyOrder() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["A"])
        graph.recordDepended(filePath: "a.kt", symbols: ["B"])
        graph.recordProvided(filePath: "b.kt", symbols: ["B"])
        graph.recordDepended(filePath: "b.kt", symbols: ["A"])
        let allFiles = ["b.kt", "a.kt", "unrelated.kt"]
        #expect(graph.recompilationSet(changedFiles: ["a.kt"], allFiles: allFiles)
            == graph.legacyRecompilationSet(changedFiles: ["a.kt"], allFiles: allFiles))
    }

    @Test
    func indirectDependencyMatchesLegacyOrder() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["A"])
        graph.recordProvided(filePath: "b.kt", symbols: ["B"])
        graph.recordDepended(filePath: "b.kt", symbols: ["A"])
        graph.recordDepended(filePath: "c.kt", symbols: ["B"])
        let allFiles = ["c.kt", "unrelated.kt", "b.kt", "a.kt"]
        #expect(graph.recompilationSet(changedFiles: ["a.kt"], allFiles: allFiles)
            == graph.legacyRecompilationSet(changedFiles: ["a.kt"], allFiles: allFiles))
    }

    @Test
    func wildcardAndEmptyPackageMatchLegacyOrder() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "p.kt", symbols: ["A"], package: "pkg")
        graph.recordWildcardImport(filePath: "q.kt", package: "pkg")
        graph.recordWildcardImport(filePath: "empty.kt", package: "")
        let allFiles = ["empty.kt", "unrelated.kt", "q.kt", "p.kt"]
        #expect(graph.recompilationSet(changedFiles: ["p.kt"], allFiles: allFiles)
            == graph.legacyRecompilationSet(changedFiles: ["p.kt"], allFiles: allFiles))
    }

    @Test
    func missingChangedFileSeedsSymbolsLikeLegacy() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "missing.kt", symbols: ["Missing"])
        graph.recordDepended(filePath: "consumer.kt", symbols: ["Missing"])
        let allFiles = ["consumer.kt", "unrelated.kt"]
        #expect(graph.recompilationSet(changedFiles: ["missing.kt"], allFiles: allFiles)
            == graph.legacyRecompilationSet(changedFiles: ["missing.kt"], allFiles: allFiles))
        #expect(graph.recompilationSet(changedFiles: ["missing.kt"], allFiles: allFiles) == ["consumer.kt"])
    }

    @Test
    func duplicateAllFilesEntriesMatchLegacyOrder() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["A"])
        let allFiles = ["unrelated.kt", "a.kt", "a.kt"]
        #expect(graph.recompilationSet(changedFiles: ["a.kt"], allFiles: allFiles)
            == graph.legacyRecompilationSet(changedFiles: ["a.kt"], allFiles: allFiles))
        #expect(graph.recompilationSet(changedFiles: ["a.kt"], allFiles: allFiles) == ["a.kt", "a.kt"])
    }
}
#endif
