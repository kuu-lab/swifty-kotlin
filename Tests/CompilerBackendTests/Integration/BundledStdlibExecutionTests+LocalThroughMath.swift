@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func mathExternalBridgeKeepsPrimitiveArguments(optimization: Int) throws {
        try compileAndRunKotlin(
            try diffCaseSource("java_lang_math_external_bridge.kt", file: #filePath),
            expectedOutput: String(repeating: "true\n", count: 9),
            moduleName: "MathExternalBridgeABI",
            allowDefaultStdlibLibrary: false,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
