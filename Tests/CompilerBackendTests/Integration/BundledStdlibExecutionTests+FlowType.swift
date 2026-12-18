@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func flowHandlesRetainTheirNominalType() throws {
        let source = try diffCaseSource("flow_erased_nominal_type.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\nfalse\nwrong type\n",
            moduleName: "FlowErasedNominalType",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
