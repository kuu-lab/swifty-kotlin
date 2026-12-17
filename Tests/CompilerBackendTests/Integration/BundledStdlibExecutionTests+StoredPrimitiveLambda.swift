@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func storedPrimitiveLambdasCheckErasedArguments() throws {
        let source = try diffCaseSource("stored_primitive_lambda_checkcast.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "TF\nflag cast\n5\nnumber cast\n8\nnull,4\n3.5\n",
            moduleName: "StoredPrimitiveLambdaCheckcast",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
