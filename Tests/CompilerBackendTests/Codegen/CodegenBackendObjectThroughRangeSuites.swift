#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendObjectEmissionTests {

    @Test
    func testCodegenDefaultObjectEmissionSmoke() throws {
        let source = """
        fun helper(v: Int) = v + 1
        fun main() = helper(41)
        """

        try withTemporaryFile(contents: source) { path in
            let tempDir = FileManager.default.temporaryDirectory

            let outputBase = tempDir.appendingPathComponent(UUID().uuidString).path
            let options = CompilerOptions(
                moduleName: "DefaultObjectSmoke",
                inputs: [path],
                outputPath: outputBase,
                emit: .object,
                target: defaultTargetTriple()
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            let objectPath = try #require(ctx.generatedObjectPath)
            #expect(FileManager.default.fileExists(atPath: objectPath))
            let objectSize = (try? FileManager.default.attributesOfItem(atPath: objectPath)[.size] as? NSNumber)?.intValue ?? 0
            #expect(objectSize > 0)
        }
    }
}

@Suite
struct CodegenBackendObjectLiteralExtensionReceiverTests {
    @Test
    func objectPropertyInitializerUsesEnclosingExtensionReceiver() throws {
        let source = try diffCaseSource(
            "kuu_2110_extension_receiver_object_property_initializer.kt",
            file: #filePath
        )
        try assertKotlinOutput(
            source,
            moduleName: "KUU2110ExtensionReceiverObjectPropertyInitializer",
            expected: "5\n"
        )
    }
}

@Suite
struct CodegenBackendRangeReversedForInRegressionTests {

    @Test
    func testIntRangeReversedForInUsesProgressionDirection() throws {
        let source = """
        fun main() {
            for (i in (1..3).reversed()) print(i)
            println()

            val progression = (1..3).reversed()
            for (i in progression) print(i)
            println()

            val range: IntRange = 1..3
            for (i in range.reversed()) print(i)
            println()

            for (i in 3 downTo 1) print(i)
            println()
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "IntRangeReversedForInRegression",
            expected:
                """
                321
                321
                321
                321
                """ + "\n"
        )
    }
}
#endif
