@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func callableReferenceArgumentsCrossBoxedReceiverBoundary() throws {
        let level = try #require(OptimizationLevel(rawValue: 0))
        try compileAndRunKotlin(
            try diffCaseSource("callable_reference_argument_boxing.kt", file: #filePath),
            expectedOutput: "true\nfalse\nA\n1.5\n2.5\ntrue\ntrue\nnull\n-0.0\n-0.0\n-0.0\n-0.0\n",
            moduleName: "CallableReferenceArgumentBoxing",
            allowDefaultStdlibLibrary: true,
            optLevel: level
        )
    }
}
