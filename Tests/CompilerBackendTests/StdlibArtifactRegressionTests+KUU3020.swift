@testable import CompilerCore
@testable import CompilerBackend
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
