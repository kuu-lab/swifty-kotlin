@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct TemporaryArtifactCleanupTests {
    @Test
    func immediateNativeRunRemovesExecutableAndObjects() throws {
        try withOutputDirectory { directory in
            try withTemporaryFile(contents: "fun main(args: Array<String>) {}") { path in
                let options = CompilerOptions(
                    moduleName: "RunTemporaryOutput",
                    inputs: [path],
                    outputPath: directory.appendingPathComponent("program").path,
                    emit: .executable,
                    target: .hostDefault(),
                    frontendFlags: ["run", "run-temp-output"],
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                )
                let result = makeTestDriver().runForTesting(options: options)
                #expect(result.exitCode == 0, "\(result.diagnostics)")
            }
            #expect(try contents(of: directory) == [])
        }
    }

    @Test(arguments: ["done\n", "mismatch\n"])
    func executionHelperRemovesExecutableAndObjects(expectedOutput: String) throws {
        try withOutputDirectory { directory in
            let run = {
                try compileAndRunKotlinSources(
                    ["fun main() { println(\"done\") }"],
                    expectedOutput: expectedOutput,
                    moduleName: "HelperTemporaryOutput",
                    allowDefaultStdlibLibrary: true,
                    outputDirectory: directory
                )
            }
            if expectedOutput == "done\n" {
                try run()
            } else {
                #expect(throws: TestCompilationFailure.self) { try run() }
            }
            #expect(try contents(of: directory) == [])
        }
    }

    @Test
    func processArtifactsAreRemovedTogether() throws {
        try withOutputDirectory { directory in
            let library = directory.appendingPathComponent("shared.kklib")
            try FileManager.default.createDirectory(
                at: library.appendingPathComponent("objects"), withIntermediateDirectories: true
            )
            let artifacts = TestProcessArtifacts()
            artifacts.removeAtExit(library.path)
            #expect(try contents(of: directory) == ["shared.kklib"])
            artifacts.removeAll()
            #expect(try contents(of: directory) == [])
        }
    }

    private func withOutputDirectory(_ body: (URL) throws -> Void) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func contents(of directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path)
    }
}
