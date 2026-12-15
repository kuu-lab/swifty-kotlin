@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testFileUseLinesListResultMemberAccessThroughArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let fixtureURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("KSwiftK-FileUseLines-\(UUID().uuidString).txt")
        try Data("alpha\nbeta\n".utf8).write(to: fixtureURL)
        defer { try? FileManager.default.removeItem(at: fixtureURL) }

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(fixtureURL.path)")
            val collected = file.useLines { it.toList() }
            println(collected.size)
            println(collected.first())
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "Bug238FileUseLinesArtifact",
            expected: "2\nalpha\n",
            expectEmptyStderr: true,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
