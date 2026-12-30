#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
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
        let declaration = """
            external fun importedSymbol(value: Int): Int
            """
        let source = """
            fun importedReference(): (Int) -> Int = ::importedSymbol
            """
        let outputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".ll").path
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        try source.write(toFile: inputPath, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: outputPath) }
        defer { try? FileManager.default.removeItem(atPath: inputPath) }

        let sources = SourceManager()
        _ = sources.addFile(
            path: "__bundled_kotlin/NativeSymbolRefExternalDeclaration.kt",
            contents: Data(declaration.utf8),
            origin: .bundledStdlib
        )
        let ctx = CompilationContext(
            options: CompilerOptions(
                moduleName: "NativeSymbolRefExternalReference",
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .llvmIR,
                target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: sources,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToKIR(ctx)
        try checkEarlyDiagnostics(ctx, expectsDiagnosticErrors: false)
        try LoweringPhase().run(ctx)
        try CodegenPhase().run(ctx)
        try checkFinalDiagnostics(ctx, expectsDiagnosticErrors: false)

        let ir = try String(contentsOfFile: outputPath, encoding: .utf8)
        #expect(ir.contains("importedSymbol"))
        #expect(ir.contains("ptrtoint"))
    }
}
#endif
