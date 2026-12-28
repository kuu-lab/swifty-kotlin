#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
