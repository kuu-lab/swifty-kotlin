@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testCatchAndFinallyCallsAtLineStartAreKept() throws {
        try compileAndRunKotlin(
            try diffCaseSource("soft_keyword_call_after_newline.kt", file: #filePath),
            expectedOutput: try diffCaseSource("soft_keyword_call_after_newline.expected", file: #filePath),
            moduleName: "KUU27163SoftKeywordCall",
            allowDefaultStdlibLibrary: true,
            expectedStderr: ""
        )
    }
}
