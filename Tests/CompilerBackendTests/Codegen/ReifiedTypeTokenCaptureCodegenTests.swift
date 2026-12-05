#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

struct ReifiedTypeTokenCaptureCodegenTests {
    @Test(arguments: [0, 2])
    func nestedReifiedArgumentSurvivesLambdaCapture(optimization: Int) throws {
        let source = """
        class Box<T>
        inline fun <reified U> matches(value: Any?): Boolean = value is U
        fun <T> invoke(block: () -> T): T = block()
        inline fun <reified T> throughLambda(value: Any?): Boolean = invoke { matches<Box<T>>(value) }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let objectPath = outputBase + ".o"
            defer { try? FileManager.default.removeItem(atPath: objectPath) }

            let options = CompilerOptions(
                moduleName: "ReifiedTypeTokenCapture",
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .object,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let result = makeTestDriver().runForTesting(options: options)
            try assertCompilationSucceeded(result)
            #expect(FileManager.default.fileExists(atPath: objectPath))
        }
    }
}
#endif
