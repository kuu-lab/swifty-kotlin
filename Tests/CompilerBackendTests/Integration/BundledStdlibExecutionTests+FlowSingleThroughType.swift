@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func flowHandlesRetainTheirNominalType(optimization: Int) throws {
        let source = try diffCaseSource("flow_erased_nominal_type.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\nfalse\nwrong type\n",
            moduleName: "FlowErasedNominalType",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
