@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func regexMatchResultsKeepTheirTypeAcrossErasureFromSource(optimization: Int) throws {
        try compileAndRunKotlin(
            try diffCaseSource("regex_match_result_erased_type.kt", file: #filePath),
            expectedOutput: "true\nfalse\na\na\na\n[a, a]\na\n",
            moduleName: "RegexMatchResultType",
            allowDefaultStdlibLibrary: false,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func reifiedClassLiteralSurvivesSuspendInlineChain(optimization: Int) throws {
        let source = try diffCaseSource("suspend_inline_crossinline_reified_class_literal.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "OK2\nOK2\nOK2\n",
            moduleName: "ReifiedClassLiteralSuspend",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
