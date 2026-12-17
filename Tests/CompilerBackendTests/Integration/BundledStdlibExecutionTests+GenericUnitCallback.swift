@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func genericUnitCallbackReturnsUnit() throws {
        let source = try diffCaseSource("generic_callback_unit_coercion.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "count=1\nvalue=42\ntrue\nwrong type\n",
            moduleName: "GenericUnitCallback",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
