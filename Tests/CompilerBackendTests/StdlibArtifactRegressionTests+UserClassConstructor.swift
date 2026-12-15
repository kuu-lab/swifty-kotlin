@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [true, false])
    func testUserDefinedPrimaryConstructorLinksWithAndWithoutStdlibArtifact(
        useArtifact: Bool
    ) throws {
        let source = """
        class A(val v: Int)
        fun main() { println(A(3).v) }
        """

        let result = try runStdlibArtifact(
            source: source,
            moduleName: "KUU3012UserClassConstructor",
            useArtifact: useArtifact,
            useDriver: true
        )
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == "3\n")
    }
}
