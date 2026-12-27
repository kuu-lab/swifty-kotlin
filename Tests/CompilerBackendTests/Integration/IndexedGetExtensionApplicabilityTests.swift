@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct IndexedGetExtensionApplicabilityTests {
    @Test
    func projectedMapLookupRejectsUnrelatedKeys() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        for (index, source) in [
            "fun main() { println(mapOf('(' to ')')[1]) }",
            "fun main() { println(mutableMapOf('(' to ')')[\"wrong\"]) }",
        ].enumerated() {
            let input = directory.appendingPathComponent("invalid\(index).kt").path
            try source.write(toFile: input, atomically: true, encoding: .utf8)
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "InvalidMapKey", inputs: [input],
                outputPath: directory.appendingPathComponent("invalid\(index)").path,
                emit: .executable, target: defaultTargetTriple(), stdlibLibraryPath: stdlib
            ))
            #expect(result.exitCode != 0, "Unrelated map key must be rejected: \(source)")
            #expect(result.diagnostics.contains { $0.severity == .error })
        }
    }

    @Test
    func importedUserOperatorRequiresLexicalImport() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Foreign").path
        try "package foreign\noperator fun List<Int>.get(key: String): Int = 7\n"
            .write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "Foreign", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))

        for imported in [false, true] {
            let input = directory.appendingPathComponent("consumer\(imported).kt").path
            let output = directory.appendingPathComponent("consumer\(imported)").path
            try ((imported ? "import foreign.get\n" : "") + "fun main() { println(listOf(1)[\"key\"]) }\n")
                .write(toFile: input, atomically: true, encoding: .utf8)
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "Consumer", inputs: [input], outputPath: output, emit: .executable,
                searchPaths: [library + ".kklib"], target: defaultTargetTriple(), stdlibLibraryPath: stdlib
            ))
            if imported {
                try assertCompilationSucceeded(result)
                let execution = try CommandRunner.run(executable: output, arguments: [])
                #expect(execution.exitCode == 0)
                #expect(execution.stdout == "7\n")
                #expect(execution.stderr.isEmpty)
            } else {
                #expect(result.exitCode != 0, "Unimported operator must not be visible")
                #expect(result.diagnostics.contains { $0.severity == .error })
            }
        }
    }
}
