@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func testOpaqueFunctionValueSelectorsReturnComparableKeys(optimization: Int) throws {
        try compileAndRunKotlin(
            try diffCaseSource("opaque_function_value_selector.kt", file: #filePath),
            expectedOutput: try diffCaseSource("opaque_function_value_selector.expected", file: #filePath),
            moduleName: "KUU27241OpaqueSelector",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }

    @Test(arguments: [0, 2])
    func testInlineWrappersForwardingAFunctionValueToGenericSelectors(optimization: Int) throws {
        try compileAndRunKotlin(
            try diffCaseSource("inline_wrapper_generic_selector.kt", file: #filePath),
            expectedOutput: try diffCaseSource("inline_wrapper_generic_selector.expected", file: #filePath),
            moduleName: "KUU27241InlineWrapperSelector",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
