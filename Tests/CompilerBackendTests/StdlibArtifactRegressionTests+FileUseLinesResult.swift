@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testFileUseLinesListResultMemberAccessThroughArtifact() throws {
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

        let result = try runStdlibArtifact(source: source, moduleName: "Bug238FileUseLinesArtifact")
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "2\nalpha\n")
        #expect(result.stderr.isEmpty)
    }
}
