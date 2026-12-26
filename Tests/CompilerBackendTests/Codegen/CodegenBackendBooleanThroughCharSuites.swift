#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendBug214PairTripleDoubleABITests {
    @Test
    func testPairAndTripleDoubleElementsSurviveSourceBackedAccessors() throws {
        let source = try diffCaseSource("bug_214_pair_double.kt")

        try assertKotlinExecutableOutput(
            source,
            moduleName: "Bug214PairTripleDoubleABI",
            expected: "1.0\n1.0\n1.0\n[1, s, 1.0]\n",
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
#endif
