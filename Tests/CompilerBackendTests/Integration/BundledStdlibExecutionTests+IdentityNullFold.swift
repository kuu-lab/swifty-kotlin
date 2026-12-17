@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func nonNullIdentityNullFoldPreservesOperands() throws {
        let source = try diffCaseSource("non_null_identity_null_fold.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\nfalse\nfalse\n4\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\n6\n",
            moduleName: "NonNullIdentityNullFold",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
