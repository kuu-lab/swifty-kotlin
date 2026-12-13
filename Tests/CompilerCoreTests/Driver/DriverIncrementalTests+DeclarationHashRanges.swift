#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension DriverIncrementalTests {
    @Test(arguments: ["fun helper(): Int", "inline fun helper(): Int", "fun helper()"])
    func declarationBodyEditUpdatesIncrementalGraph(functionHeader: String) throws {
        try withTemporaryFiles(contents: [
            "\(functionHeader) = 1",
            "fun caller(): Int = helper()",
            "fun unrelated(): Int = 7",
        ]) { paths in
            let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: scratch) }
            let cachePath = scratch.appendingPathComponent("cache").path
            let options = CompilerOptions(
                moduleName: "Test", inputs: paths, outputPath: scratch.appendingPathComponent("output").path,
                emit: .kirDump, target: defaultTargetTriple(), frontendFlags: ["incremental-stats"],
                includeStdlib: false, incrementalCachePath: cachePath
            )

            func compileAndLoadGraph() throws -> DeclarationDependencyGraph {
                let result = CompilerDriver().runForTesting(options: options)
                try #require(result.exitCode == 0, "Diagnostics: \(result.diagnostics.map(\.message))")
                let cache = IncrementalCompilationCache(cachePath: cachePath)
                cache.loadPreviousState()
                return try #require(cache.dependencyGraph?.declarationGraph)
            }

            let original = try compileAndLoadGraph()
            try "\(functionHeader) = 200".write(toFile: paths[0], atomically: true, encoding: .utf8)
            let edited = try compileAndLoadGraph()

            let helper = try #require(edited.units.values.first { $0.id.hasSuffix("::helper#0") })
            let originalHelper = try #require(original.units[helper.id])
            let caller = try #require(edited.units.values.first { $0.id.hasSuffix("::caller#0") })
            let affectsCaller = functionHeader != "fun helper(): Int"
            let expectedInvalidations: Set<String> = affectsCaller ? [helper.id, caller.id] : [helper.id]
            #expect(caller.references.contains(helper.id))
            #expect(helper.bodyHash != originalHelper.bodyHash)
            #expect((helper.signatureHash != originalHelper.signatureHash) == affectsCaller)
            #expect(edited.invalidated(since: original) == expectedInvalidations)
        }
    }
}
#endif
