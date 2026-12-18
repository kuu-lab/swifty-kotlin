#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testOverloadedGenericCallPropagatesExpectedResultToNestedLambda() throws {
        let optLevel: OptimizationLevel = .O0
        let artifactPath = try testStdlibArtifactPath()
        let source = try diffCaseSource("kuu_2299_overloaded_generic_call_implicit_it.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU2299OverloadedGenericCall",
            expected: "OK\nOK\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true,
            timeout: 10
        )
    }
}
#endif
