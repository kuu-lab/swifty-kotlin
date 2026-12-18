#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

@Suite
struct CodegenBackendLocalClassInheritedCaptureTests {
    @Test
    func inheritedCaptureFieldsAreInitialized() throws {
        let source = try diffCaseSource("local_class_inherited_capture.kt", file: #filePath)
        _ = try testStdlibArtifactPath()
        try assertKotlinOutput(
            source,
            moduleName: "KUU2272LocalClassInheritedCapture",
            expected: "OK\nOK\nOK\nOK\nbase|derived\nOK\n",
            optLevel: OptimizationLevel.O0,
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
