@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testImplicitNoArgConstructorLinksWithSharedStdlibArtifact() throws {
        let source = """
        class P
        fun main() { P(); println("ok") }
        """

        let result = try runStdlibArtifact(source: source, moduleName: "KUU3020ImplicitConstructorArtifact")
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "ok\n")
    }
}
