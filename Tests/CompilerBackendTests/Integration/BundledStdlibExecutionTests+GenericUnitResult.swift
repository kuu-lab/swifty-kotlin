@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func genericUnitResultIsCoercedWithoutCasting() throws {
        let source = try diffCaseSource("generic_unit_result_coercion.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "before=false\ncompletion=ok\nresult=kotlin.Unit done=true\nused=kotlin.Unit\ndiscarded=ok\nstring=cast\nexplicit=cast\n",
            moduleName: "GenericUnitResultCoercion",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
