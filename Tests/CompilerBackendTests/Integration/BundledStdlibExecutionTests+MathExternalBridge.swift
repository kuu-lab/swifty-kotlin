@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func mathExternalBridgeKeepsPrimitiveArguments() throws {
        try compileAndRunKotlin(
            try diffCaseSource("java_lang_math_external_bridge.kt", file: #filePath),
            expectedOutput: String(repeating: "true\n", count: 9),
            moduleName: "MathExternalBridgeABI",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
