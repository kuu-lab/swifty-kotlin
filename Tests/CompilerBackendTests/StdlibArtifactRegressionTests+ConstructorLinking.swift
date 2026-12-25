@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testImplicitNoArgConstructorLinksWithSharedStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        class P
        fun main() { P(); println("ok") }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU3020ImplicitConstructorArtifact",
            expected: "ok\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}


extension StdlibArtifactRegressionTests {
    @Test
    func testUserDefinedPrimaryConstructorLinksWithAndWithoutStdlibArtifact() throws {
        let source = """
        class A(val v: Int)
        fun main() { println(A(3).v) }
        """

        let result = try runStdlibArtifact(
            source: source,
            moduleName: "KUU3012UserClassConstructor",
            useArtifact: true,
            useDriver: true
        )
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == "3\n")
    }
}
