@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func nullableErasedUpperBoundsPreserveNullAndCheckValues() throws {
        let source = try diffCaseSource("nullable_erased_upper_bound.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "null\n7\nwrong type\nnull\nnull\n1\n3\n",
            moduleName: "NullableErasedUpperBound",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
