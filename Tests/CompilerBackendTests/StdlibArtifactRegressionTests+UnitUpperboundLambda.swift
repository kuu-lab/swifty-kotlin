#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing
import TestStdlibCache

extension StdlibArtifactRegressionTests {
    @Test
    func testUnitUpperboundLambdaReturnType() throws {
        let optLevel: OptimizationLevel = .O0
        let artifactPath = try testStdlibArtifactPath()
        let source = try diffCaseSource("unit_upperbound_lambda_return_type.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "UnitUpperboundLambdaReturnType",
            expected: "OK\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
#endif
