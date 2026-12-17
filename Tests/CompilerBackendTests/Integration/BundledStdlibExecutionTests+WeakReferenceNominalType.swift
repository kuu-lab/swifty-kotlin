@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func weakReferenceRetainsTypeAcrossErasure() throws {
        try compileAndRunKotlin(
            try diffCaseSource("weak_reference_nominal_type.kt", file: #filePath),
            expectedOutput: "true\ntrue\ntrue\nfalse\n",
            moduleName: "WeakReferenceNominalType",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
