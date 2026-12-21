#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendArrayHOFTests {

    @Test(arguments: [false, true])
    func testCodegenArraySumOfDoubleSelectorRepresentations(optimized: Bool) throws {
        let source = try diffCaseSource("array_sum_of_double.kt")

        try assertKotlinOutput(
            source,
            moduleName: "ArraySumOfDoubleSelectors",
            expected: "6.0\n-0.75\n5.0\n0.0\n0.75\n",
            optLevel: optimized ? .O2 : .O0,
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
