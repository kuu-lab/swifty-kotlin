import CompilerCore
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
