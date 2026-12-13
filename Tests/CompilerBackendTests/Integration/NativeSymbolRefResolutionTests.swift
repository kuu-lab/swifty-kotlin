#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct NativeSymbolRefResolutionTests {
    @Test
    func parameterHasHighestPriority() {
        let plan = LeanNativeSymbolRefResolutionPlanner.authoritativePlan(
            hasParameter: true,
            hasInternalFunction: true,
            hasGlobal: true,
            hasExternalFunction: true
        )
        #expect(plan.candidate == .parameter)
    }

    @Test
    func internalFunctionPrecedesGlobalAndExternal() {
        let plan = LeanNativeSymbolRefResolutionPlanner.authoritativePlan(
            hasParameter: false,
            hasInternalFunction: true,
            hasGlobal: true,
            hasExternalFunction: true
        )
        #expect(plan.candidate == .internalFunction)
        #expect(plan.failureAction == .continueSearch)
    }

    @Test
    func globalPrecedesExternalAndFailureReturnsZero() {
        let plan = LeanNativeSymbolRefResolutionPlanner.authoritativePlan(
            hasParameter: false,
            hasInternalFunction: false,
            hasGlobal: true,
            hasExternalFunction: true
        )
        #expect(plan.candidate == .global)
        #expect(plan.failureAction == .returnZero)
    }

    @Test
    func externalIsLastCandidateAndFailureReturnsZero() {
        let plan = LeanNativeSymbolRefResolutionPlanner.authoritativePlan(
            hasParameter: false,
            hasInternalFunction: false,
            hasGlobal: false,
            hasExternalFunction: true
        )
        #expect(plan.candidate == .externalFunction)
        #expect(plan.failureAction == .returnZero)
    }

    @Test
    func noAvailableCandidateResolvesToZero() {
        let plan = LeanNativeSymbolRefResolutionPlanner.authoritativePlan(
            hasParameter: false,
            hasInternalFunction: false,
            hasGlobal: false,
            hasExternalFunction: false
        )
        #expect(plan.candidate == .zero)
        #expect(plan.failureAction == .returnZero)
    }

    @Test
    func productionNativeIRAndExecutionResolveParametersInternalFunctionsAndGlobals() throws {
        let source = """
            object Storage {
                val base: Int = 40
            }

            fun addBase(value: Int): Int = value + Storage.base

            fun invoke(function: (Int) -> Int, value: Int): Int = function(value)

            fun validate(actual: Int) {
                if (actual == 42) return
                val zero = actual - actual
                val failure = 1 / zero
            }

            fun main() {
                validate(invoke(::addBase, 2))
            }
            """
        let outputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        try source.write(toFile: inputPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: outputPath) }
        defer { try? FileManager.default.removeItem(atPath: inputPath) }

        let ctx = try runCodegenPipeline(
            inputPath: inputPath,
            moduleName: "NativeSymbolRefResolution",
            emit: .executable,
            outputPath: outputPath,
            allowDefaultStdlibLibrary: false,
            includeStdlib: false,
            prepareTestStdlibCache: false
        )
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: outputPath, arguments: [])
        #expect(result.exitCode == 0)
    }

    @Test
    func externalFunctionReferenceIsEmittedThroughProductionLLVMIR() throws {
        let source = """
            external fun importedSymbol(value: Int): Int

            fun importedReference(): (Int) -> Int = ::importedSymbol
            """
        let outputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".ll").path
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        try source.write(toFile: inputPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: outputPath) }
        defer { try? FileManager.default.removeItem(atPath: inputPath) }

        _ = try runCodegenPipeline(
            inputPath: inputPath,
            moduleName: "NativeSymbolRefExternalReference",
            emit: .llvmIR,
            outputPath: outputPath,
            allowDefaultStdlibLibrary: false,
            includeStdlib: false,
            prepareTestStdlibCache: false
        )

        let ir = try String(contentsOfFile: outputPath, encoding: .utf8)
        #expect(ir.contains("importedSymbol"))
        #expect(ir.contains("ptrtoint"))
    }
}
#endif
