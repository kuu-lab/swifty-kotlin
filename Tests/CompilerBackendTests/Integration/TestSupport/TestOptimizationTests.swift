import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct TestOptimizationTests {
    @Test
    func unsetAndUnrecognizedValuesUseO0() {
        #expect(TestOptimization.parse(nil) == .O0)
        #expect(TestOptimization.parse("O0") == .O0)
        #expect(TestOptimization.parse("invalid") == .O0)
    }

    @Test
    func environmentMaySelectO2() {
        #expect(TestOptimization.parse("O2") == .O2)
        #expect(TestOptimization.parse(" o2 ") == .O2)
    }

    @Test
    func resolvesTheActualProcessSetting() {
        let configured = ProcessInfo.processInfo.environment["KSWIFTK_TEST_OPT_LEVEL"]
        let expected: OptimizationLevel =
            configured?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "O2" ? .O2 : .O0
        #expect(TestOptimization.resolve(emit: .executable, explicit: nil) == expected)
        #expect(TestOptimization.resolve(emit: .jvmClass, explicit: nil) == .O0)
    }

    @Test
    func nativeCodegenUsesTheResolvedOptimization() throws {
        try withTemporaryFile(contents: "fun main() { val value = 7 * 6 }") { input in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output + ".ll") }
            let context = try runCodegenPipeline(
                inputPath: input, moduleName: "TestOptimization", emit: .llvmIR, outputPath: output,
                allowDefaultStdlibLibrary: false, includeStdlib: false, prepareTestStdlibCache: false
            )
            #expect(context.options.optLevel == TestOptimization.defaultLevel)
            #expect(!context.diagnostics.hasError)
        }
    }

    @Test
    func nativeOptionsUseTheDefaultWithoutChangingExplicitLevelsOrJvmDefaults() {
        func options(emit: EmitMode, explicit: OptimizationLevel? = nil) -> CompilerOptions {
            makeTestOptions(
                moduleName: "TestOptimizationTests", inputs: [], outputPath: "unused",
                emit: emit, allowDefaultStdlibLibrary: false, optLevel: explicit
            )
        }

        #expect(options(emit: .executable).optLevel == TestOptimization.defaultLevel)
        #expect(options(emit: .executable, explicit: .O0).optLevel == .O0)
        #expect(options(emit: .executable, explicit: .O2).optLevel == .O2)
        #expect(options(emit: .jvmJar).optLevel == .O0)
        #expect(options(emit: .jvmJar, explicit: .O2).optLevel == .O2)
    }
}
