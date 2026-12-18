@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func regexMatchResultsKeepTheirTypeAcrossErasure() throws {
        try compileAndRunKotlin(
            try diffCaseSource("regex_match_result_erased_type.kt", file: #filePath),
            expectedOutput: "true\nfalse\na\na\na\n[a, a]\na\n",
            moduleName: "RegexMatchResultType",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
