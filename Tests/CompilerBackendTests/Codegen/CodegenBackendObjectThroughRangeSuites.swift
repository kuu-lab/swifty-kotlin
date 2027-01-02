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
            defer { removeTestExecutable(atPath: outputBase) }
            let options = CompilerOptions(
                moduleName: "DefaultObjectSmoke",
                inputs: [path],
                outputPath: outputBase,
                emit: .object,
                target: TargetTriple.hostDefault(),
                includeStdlib: false
            )
            let ctx = makeBackendTestContext(options: options)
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
#endif
