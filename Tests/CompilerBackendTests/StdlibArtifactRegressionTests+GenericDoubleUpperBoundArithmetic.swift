#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testGenericDoubleUpperBoundArithmetic() throws {
        let source = try diffCaseSource("generic_double_upper_bound_arithmetic.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "GenericDoubleUpperBoundArithmetic",
            expected: "4.0\n2.0\n",
            expectEmptyStderr: true,
            requireNoDiagnosticErrors: true,
            timeout: 10
        )
    }
}
#endif
