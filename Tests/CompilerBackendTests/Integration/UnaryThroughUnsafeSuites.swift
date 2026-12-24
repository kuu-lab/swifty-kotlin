@testable import CompilerCore
import Foundation
import Testing

@Suite
struct UnsafeVarianceProjectedReceiverTests {
    @Test(arguments: [0, 2])
    func testReferenceCaseRunsForSourceStdlib(
        optimization: Int
    ) throws {
        try compileAndRunKotlin(
            try diffCaseSource("unsafe_variance_projected_receiver.kt", file: #filePath),
            expectedOutput: "OK",
            moduleName: "UnsafeVarianceProjectedReceiver",
            allowDefaultStdlibLibrary: false,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
