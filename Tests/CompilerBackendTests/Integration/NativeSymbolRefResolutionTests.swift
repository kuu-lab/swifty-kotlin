#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct NativeSymbolRefResolutionTests {

    @Test
    func denseSymbolReferenceCachePreservesEveryPriorityAndFailureRoute() {
        typealias Planner = LeanNativeSymbolRefResolutionPlanner
        let expected: [Planner.Candidate] = [
            .zero, .parameter, .internalFunction, .parameter,
            .global, .parameter, .internalFunction, .parameter,
            .externalFunction, .parameter, .internalFunction, .parameter,
            .global, .parameter, .internalFunction, .parameter,
        ]
        // Exercise higher keys first as well as the normal ascending order.
        for key in Array(expected.indices.reversed()) + Array(expected.indices) {
            let plan = Planner.authoritativePlan(
                hasParameter: key & 1 != 0,
                hasInternalFunction: key & 2 != 0,
                hasGlobal: key & 4 != 0,
                hasExternalFunction: key & 8 != 0
            )
            #expect(plan.candidate == expected[key])
            #expect(plan.failureAction == (expected[key] == .internalFunction ? .continueSearch : .returnZero))
        }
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
