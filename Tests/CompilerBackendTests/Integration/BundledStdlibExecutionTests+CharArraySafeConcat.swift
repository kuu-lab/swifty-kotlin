@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func nullableCharArrayConcatPassesItsReceiver() throws {
        try compileAndRunKotlin(
            try diffCaseSource("chararray_concat_to_string_safe_call.kt", file: #filePath),
            expectedOutput: "hi\nnull\nok\ncustom\nnull\nx\n1\n",
            moduleName: "NullableCharArrayConcat",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
