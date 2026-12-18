@testable import CompilerCore
import Foundation
import Testing

@Suite
struct UnsafeVarianceProjectedReceiverTests {
    @Test
    func testReferenceCaseRunsForSourceAndLibraryStdlib() throws {
        try compileAndRunKotlin(
            try diffCaseSource("unsafe_variance_projected_receiver.kt", file: #filePath),
            expectedOutput: "OK",
            moduleName: "UnsafeVarianceProjectedReceiver",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
