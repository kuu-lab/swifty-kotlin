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

    @Test
    func sortedEncodingHandlesMixedNamesSharedHashesAndInsertionOrders() {
        let oldUnits = [
            unit("α", "shared", "a-body"),
            unit("β", "shared", "b-body", references: ["α", "external😀"]),
            unit("γ", "c-signature", "c-body", references: ["β"]),
            unit("删", "removed", "shared"),
            unit("依存", "shared", "shared", references: ["删"]),
            unit("body😀", "body-signature", "old-body"),
            unit("bodyCaller", "shared", "shared", references: ["body😀"]),
        ]
        let newUnits = [
            unit("α", "changed", "a-body"),
            oldUnits[1], oldUnits[2], oldUnits[4],
            unit("body😀", "body-signature", "new-body"),
            oldUnits[6], unit("added", "shared", "shared", references: ["outside"]),
        ]
        let expected: Set<String> = ["α", "β", "依存", "body😀", "added"]
        func orderings(_ units: [DeclarationUnit]) -> [[DeclarationUnit]] {
            [units, Array(units.reversed()), Array(units.dropFirst()) + Array(units.prefix(1))]
        }
        for oldOrder in orderings(oldUnits) {
            for newOrder in orderings(newUnits) {
                let old = DeclarationDependencyGraph(units: oldOrder)
                let new = DeclarationDependencyGraph(units: newOrder)
                #expect(new.invalidated(since: old) == expected)
                #expect(new.invalidated(since: new).isEmpty)
            }
        }

        // Existing last-unit-wins semantics survive duplicate declaration IDs.
        let duplicate = unit("α", "discarded", "discarded")
        let old = DeclarationDependencyGraph(units: [duplicate] + oldUnits)
        let new = DeclarationDependencyGraph(units: newUnits)
        #expect(new.invalidated(since: old) == expected)
    }
}

@Suite
struct DependencyGraphTests {
    // MARK: - Basic mutation and query

    @Test
    func testRecordProvidedAndQuery() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["Foo", "Bar"])
        #expect(graph.provided(by: "a.kt") == ["Foo", "Bar"])
    }

    @Test
    func testRecordDependedAndQuery() {
        let graph = DependencyGraph()
        graph.recordDepended(filePath: "b.kt", symbols: ["Baz"])
        #expect(graph.depended(by: "b.kt") == ["Baz"])
    }

    @Test
    func testProvidedReturnsEmptyForUnknownFile() {
        let graph = DependencyGraph()
        #expect(graph.provided(by: "unknown.kt") == [])
    }

    @Test
    func testDependedReturnsEmptyForUnknownFile() {
        let graph = DependencyGraph()
        #expect(graph.depended(by: "unknown.kt") == [])
    }

    // MARK: - trackedFiles

    @Test
    func testTrackedFilesReturnsSortedUnion() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "b.kt", symbols: ["B"])
        graph.recordDepended(filePath: "a.kt", symbols: ["A"])
        #expect(graph.trackedFiles == ["a.kt", "b.kt"])
    }

    @Test
    func testTrackedFilesReturnsEmptyWhenEmpty() {
        let graph = DependencyGraph()
        #expect(graph.trackedFiles == [])
    }

    // MARK: - recompilationSet

    @Test
    func testRecompilationSetWithEmptyChangedFiles() {
        let graph = DependencyGraph()
        let result = graph.recompilationSet(changedFiles: [], allFiles: ["a.kt"])
        #expect(result == [])
    }

    @Test
    func testRecompilationSetIncludesChangedFiles() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["Foo"])
        let result = graph.recompilationSet(
            changedFiles: ["a.kt"],
            allFiles: ["a.kt", "b.kt"]
        )
        #expect(result.contains("a.kt"))
    }

    @Test
    func testRecompilationSetIncludesDependentFiles() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["Foo"])
        graph.recordDepended(filePath: "b.kt", symbols: ["Foo"])
        let result = graph.recompilationSet(
            changedFiles: ["a.kt"],
            allFiles: ["a.kt", "b.kt"]
        )
        #expect(result == ["a.kt", "b.kt"])
    }

    @Test
    func testRecompilationSetTransitiveDependencies() {
        let graph = DependencyGraph()
        // a provides Foo, b depends on Foo and provides Bar, c depends on Bar
        graph.recordProvided(filePath: "a.kt", symbols: ["Foo"])
        graph.recordProvided(filePath: "b.kt", symbols: ["Bar"])
        graph.recordDepended(filePath: "b.kt", symbols: ["Foo"])
        graph.recordDepended(filePath: "c.kt", symbols: ["Bar"])

        let result = graph.recompilationSet(
            changedFiles: ["a.kt"],
            allFiles: ["a.kt", "b.kt", "c.kt"]
        )
        #expect(Set(result) == Set(["a.kt", "b.kt", "c.kt"]))
    }

    @Test
    func testRecompilationSetDoesNotIncludeUnrelatedFiles() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["Foo"])
        graph.recordDepended(filePath: "b.kt", symbols: ["Unrelated"])

        let result = graph.recompilationSet(
            changedFiles: ["a.kt"],
            allFiles: ["a.kt", "b.kt"]
        )
        #expect(result == ["a.kt"])
    }

    @Test
    func testRecompilationSetIncludesPackageWildcardDependents() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "p.kt", symbols: ["Foo"], package: "pkg")
        graph.recordWildcardImport(filePath: "q.kt", package: "pkg")

        let result = graph.recompilationSet(
            changedFiles: ["p.kt"],
            allFiles: ["p.kt", "q.kt"]
        )
        #expect(result == ["p.kt", "q.kt"])
    }

    @Test
    func testRecompilationSetDoesNotMatchWildcardFromAnotherPackage() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "p.kt", symbols: ["Foo"], package: "pkg")
        graph.recordWildcardImport(filePath: "q.kt", package: "other")

        let result = graph.recompilationSet(
            changedFiles: ["p.kt"],
            allFiles: ["p.kt", "q.kt"]
        )
        #expect(result == ["p.kt"])
    }

    @Test
    func testRecompilationSetDeepDependencyChain() {
        let graph = DependencyGraph()
        // f0 provides S0; each f<i> depends on S<i-1> and provides S<i>.
        let depth = 16
        let files = (0 ..< depth).map { "f\($0).kt" }
        for index in 0 ..< depth {
            graph.recordProvided(filePath: files[index], symbols: ["S\(index)"])
            if index > 0 {
                graph.recordDepended(filePath: files[index], symbols: ["S\(index - 1)"])
            }
        }

        let result = graph.recompilationSet(
            changedFiles: [files[0]],
            allFiles: files
        )
        #expect(result == files)
    }

    @Test
    func testRecompilationSetPreservesAllFilesOrder() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["X"])
        graph.recordDepended(filePath: "c.kt", symbols: ["X"])

        let result = graph.recompilationSet(
            changedFiles: ["a.kt"],
            allFiles: ["c.kt", "b.kt", "a.kt"]
        )
        // Should preserve allFiles order
        #expect(result == ["c.kt", "a.kt"])
    }

    // MARK: - Serialization

    @Test
    func testSerializeAndDeserializeRoundTrip() throws {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["Foo", "Bar"], package: "pkg")
        graph.recordDepended(filePath: "b.kt", symbols: ["Foo"])
        graph.recordWildcardImport(filePath: "b.kt", package: "pkg")

        let data = try graph.serialize()
        let restored = try DependencyGraph.deserialize(from: data)

        #expect(restored.provided(by: "a.kt") == ["Foo", "Bar"])
        #expect(restored.depended(by: "b.kt") == ["Foo"])
        #expect(restored.wildcardImportedPackages(by: "b.kt") == ["pkg"])
        #expect(restored.trackedFiles == ["a.kt", "b.kt"])
    }

    @Test
    func testSerializeEmptyGraph() throws {
        let graph = DependencyGraph()
        let data = try graph.serialize()
        let restored = try DependencyGraph.deserialize(from: data)
        #expect(restored.trackedFiles == [])
    }

    @Test
    func testDeserializeInvalidDataThrows() {
        let invalidData = Data("not json".utf8)
        #expect(throws: (any Error).self) { try DependencyGraph.deserialize(from: invalidData) }
    }
}

@Suite
struct DependencyRecompilationLeanTests {

    @Test
    func cyclicGraphRecompilesDependents() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["A"])
        graph.recordDepended(filePath: "a.kt", symbols: ["B"])
        graph.recordProvided(filePath: "b.kt", symbols: ["B"])
        graph.recordDepended(filePath: "b.kt", symbols: ["A"])
        let allFiles = ["b.kt", "a.kt", "unrelated.kt"]
        #expect(graph.recompilationSet(changedFiles: ["a.kt"], allFiles: allFiles) == ["b.kt", "a.kt"])
    }

    @Test
    func indirectDependencyRecompilesTransitiveDependents() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["A"])
        graph.recordProvided(filePath: "b.kt", symbols: ["B"])
        graph.recordDepended(filePath: "b.kt", symbols: ["A"])
        graph.recordDepended(filePath: "c.kt", symbols: ["B"])
        let allFiles = ["c.kt", "unrelated.kt", "b.kt", "a.kt"]
        #expect(graph.recompilationSet(changedFiles: ["a.kt"], allFiles: allFiles) == ["c.kt", "b.kt", "a.kt"])
    }

    @Test
    func wildcardAndEmptyPackageRecompileImporters() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "p.kt", symbols: ["A"], package: "pkg")
        graph.recordWildcardImport(filePath: "q.kt", package: "pkg")
        graph.recordWildcardImport(filePath: "empty.kt", package: "")
        let allFiles = ["empty.kt", "unrelated.kt", "q.kt", "p.kt"]
        #expect(graph.recompilationSet(changedFiles: ["p.kt"], allFiles: allFiles) == ["empty.kt", "q.kt", "p.kt"])
    }

    @Test
    func missingChangedFileSeedsSymbols() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "missing.kt", symbols: ["Missing"])
        graph.recordDepended(filePath: "consumer.kt", symbols: ["Missing"])
        let allFiles = ["consumer.kt", "unrelated.kt"]
        #expect(graph.recompilationSet(changedFiles: ["missing.kt"], allFiles: allFiles) == ["consumer.kt"])
    }

    @Test
    func missingChangesPreserveMixedDependencyAndDuplicateRequestOrder() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "missing-β.kt", symbols: ["Ω", "Z"], package: "pkg")
        graph.recordProvided(filePath: "missing-a.kt", symbols: ["A"], package: "other")
        graph.recordDepended(filePath: "direct.kt", symbols: ["Ω", "A"])
        graph.recordProvided(filePath: "direct.kt", symbols: ["next"], package: "consumer")
        graph.recordWildcardImport(filePath: "wildcard.kt", package: "pkg")
        graph.recordWildcardImport(filePath: "wildcard.kt", package: "other")
        graph.recordDepended(filePath: "transitive.kt", symbols: ["next"])

        let allFiles = ["transitive.kt", "unrelated.kt", "wildcard.kt", "direct.kt", "direct.kt"]
        #expect(graph.recompilationSet(
            changedFiles: ["missing-β.kt", "missing-a.kt"],
            allFiles: allFiles
        ) == ["transitive.kt", "wildcard.kt", "direct.kt", "direct.kt"])
    }

    @Test
    func duplicateAllFilesEntriesRecompileEachEntry() {
        let graph = DependencyGraph()
        graph.recordProvided(filePath: "a.kt", symbols: ["A"])
        let allFiles = ["unrelated.kt", "a.kt", "a.kt"]
        #expect(graph.recompilationSet(changedFiles: ["a.kt"], allFiles: allFiles) == ["a.kt", "a.kt"])
    }
}
#endif
