@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func coroutineNameRetainsItsContextType() throws {
        try compileAndRunKotlin(
            try diffCaseSource("coroutine_name_erased_type.kt", file: #filePath),
            expectedOutput: "true\ntrue\ntrue\nfalse\nfirst\nfirst\nnull\nfirst\ntrue\n",
            moduleName: "CoroutineNameType",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
