#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeAssignmentTargetEmissionTests {
    @Test
    func branchAndThrowMergesVerifyAndRunAtO0AndO2() throws {
        let source = """
        fun risky(value: Int): Int {
            if (value < 0) throw IllegalArgumentException("negative")
            return value + 10
        }

        fun choose(flag: Boolean, value: Int): Int {
            var result = -1
            try {
                if (flag) {
                    result = risky(value)
                } else {
                    result = risky(value + 1)
                }
            } catch (error: IllegalArgumentException) {
                result = if (flag) 17 else 29
            }
            return result + 1
        }

        fun main() {
            println(choose(true, 5))
            println(choose(false, -2))
            println(choose(false, -1))
        }
        """

        try withTemporaryFile(contents: source) { path in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + ".ll").path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let context = try runCodegenPipeline(
                inputPath: path,
                moduleName: "NativeAssignmentTargetIR",
                emit: .llvmIR,
                outputPath: output,
                optLevel: .O2
            )
            let irPath = try #require(context.generatedLLVMIRPath)
            let ir = try String(contentsOfFile: irPath, encoding: .utf8)
            #expect(!ir.isEmpty)
            #expect(ir.contains("define "))
        }

        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "NativeAssignmentTargetExecution",
                expected: "16\n30\n11\n",
                optLevel: optLevel
            )
        }
    }
}
#endif
