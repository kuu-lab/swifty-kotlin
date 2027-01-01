@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true], [0, 2])
    func testBackgroundScopeSharesTimeAndCancelsOutstandingWork(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "test_background_scope.kt",
            moduleName: "TestBackgroundScope",
            expected: "true\ntrue\n12\n8\n12\n1\ntrue\ntrue\n7\ntrue\nforeground\nbackground\n",
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }
}
