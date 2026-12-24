#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BuildKIRPhaseTimingTests {
    @Test
    func timingPreservesMultifileKIRAndInitializerOrder() throws {
        func build(timer: PhaseTimer?) throws -> String {
            let inputs = ["/virtual/One.kt", "/virtual/Two.kt"]
            let ctx = makeCompilationContext(inputs: inputs, includeStdlib: false)
            _ = ctx.sourceManager.addFile(path: inputs[0], contents: Data("""
            val one = 1
            fun value(): Int = one
            """.utf8))
            _ = ctx.sourceManager.addFile(path: inputs[1], contents: Data("""
            val two = value()
            fun main(): Int = two
            """.utf8))
            try runSema(ctx)
            if let timer { ctx.installPhaseTimer(timer) }
            timer?.beginPhase("BuildKIR")
            defer { timer?.endPhase() }
            try BuildKIRPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError)
            return try #require(ctx.kir).dump(interner: ctx.interner, symbols: ctx.sema?.symbols)
        }

        let unmeasured = try build(timer: nil)
        let timer = PhaseTimer()
        let measured = try build(timer: timer)
        #expect(unmeasured == measured)
        let phase = try #require(timer.phaseRecords.first)
        #expect(phase.name == "BuildKIR")
        #expect(phase.subRecords.map(\.name) == [
            "moduleSetup", "propertyConstantInitializers", "functionDefaultArguments",
            "skippedBundledFiles", "lowerSourceFiles", "synthesizeCompanionsAndEnumHelpers",
            "prepareInitializerCalls", "lowerImportedKlibs", "synthesizeLibraryInitializer",
            "finalizeTopLevelInitializers", "finalizeGeneratedDeclarations",
        ])
    }
}
#endif
