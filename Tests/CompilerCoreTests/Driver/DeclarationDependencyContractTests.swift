#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct DeclarationGraphProjectionTests {
    @Test
    func mixedTopLevelDeclarationProjectionPreservesKindsOrdinalsAndHashes() throws {
        let source = """
        package graph
        interface I {}
        object O : I {}
        class C {}
        typealias Alias = C
        val value: Int = 1
        enum class E { Red, Blue }
        fun pick(x: Int): Int { return x + value }
        fun pick(x: Long): Long { return x }
        """
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let path = root.appendingPathComponent("mixed.kt").path
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try LoadSourcesPhase().run(ctx)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        let ast = try #require(ctx.ast)
        let graph = DeclarationGraphBuilder.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        let wholeNames = ["I", "O", "C", "Alias", "value", "E"]
        let qualified = wholeNames.map { "graph.\($0)#0" } + ["graph.pick#0", "graph.pick#1"]
        let names = Set(graph.units.keys.map { $0.components(separatedBy: "::").last ?? "" })
        #expect(names == Set(qualified))
        #expect(graph.units.count == qualified.count) // nested enum entries do not become top-level units
        func unit(_ suffix: String) throws -> DeclarationUnit {
            try #require(graph.units.values.first { $0.id.hasSuffix(suffix) })
        }
        for name in wholeNames {
            let value = try unit("graph.\(name)#0")
            #expect(value.signatureHash == value.bodyHash)
        }
        for ordinal in [0, 1] {
            let function = try unit("graph.pick#\(ordinal)")
            #expect(function.signatureHash != function.bodyHash)
        }
        let first = try unit("graph.pick#0")
        let value = try unit("graph.value#0")
        #expect(first.references.contains(value.id))
    }
}

@Suite
struct DriverDependencyCollectorTests {
    @Test
    func collectsNestedDependenciesWithoutLeakingAcrossFiles() throws {
        try withTemporaryFiles(contents: [
            """
            package fixtures
            class Payload
            fun produce(): Payload = Payload()
            fun bodyRef(): Int = 7
            """,
            """
            package fixtures
            import fixtures.Payload as Alias
            typealias Transform = (Alias) -> Alias
            fun consume(value: Alias = produce()): Alias {
                fun local(input: Alias): Alias = input
                bodyRef()
                return local(value)
            }
            """,
            """
            package independent
            fun isolated(): Int = 1
            """,
        ]) { paths in
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("dependency-collector-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: directory) }
            let cachePath = directory.appendingPathComponent("cache").path
            let options = CompilerOptions(
                moduleName: "Test", inputs: paths,
                outputPath: directory.appendingPathComponent("output").path,
                emit: .kirDump, target: defaultTargetTriple(),
                frontendFlags: ["incremental"], includeStdlib: false,
                incrementalCachePath: cachePath
            )
            let result = CompilerDriver().runForTesting(options: options)
            #expect(result.exitCode == 0, "Diagnostics: \(result.diagnostics.map(\.message))")

            let cache = IncrementalCompilationCache(cachePath: cachePath)
            cache.loadPreviousState()
            let graph = try #require(cache.dependencyGraph)
            let consumerDependencies = graph.depended(by: paths[1])
            #expect(consumerDependencies.contains("Alias"))
            #expect(consumerDependencies.contains("produce"))
            #expect(consumerDependencies.contains("bodyRef"))
            let isolatedDependencies = graph.depended(by: paths[2])
            #expect(isolatedDependencies.contains("Int"))
            #expect(isolatedDependencies.isDisjoint(with: ["Alias", "produce", "bodyRef"]))

            try """
            package fixtures
            class Payload
            fun produce(): Payload = Payload()
            fun bodyRef(): Int = 8
            """.write(toFile: paths[0], atomically: true, encoding: .utf8)
            cache.computeCurrentFingerprints(for: paths)
            let recompilationSet = try #require(cache.recompilationSet(allPaths: paths, options: options))
            #expect(recompilationSet == Set([paths[0], paths[1]]))
        }
    }
}
#endif
