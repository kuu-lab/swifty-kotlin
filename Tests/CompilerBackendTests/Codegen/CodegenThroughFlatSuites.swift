@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenEnumEntryImportTests {
    @Test(arguments: [false, true])
    func wildcardImportAcrossFilesPrintsEntriesAndExhaustiveWhen(
        useArtifact: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try withTemporaryFiles(contents: [
            "package tokens\nenum class Kind { PLUS, MINUS }",
            """
            import tokens.Kind.*
            fun main(){println(PLUS);println(when(PLUS){PLUS->3;MINUS->-3})}
            """,
        ]) { paths in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let output = directory.appendingPathComponent("consumer").path
            let options = CompilerOptions(
                moduleName: "EnumEntryWildcardImport",
                inputs: paths,
                outputPath: output,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                stdlibLibraryPath: useArtifact ? try testStdlibArtifactPath() : nil,
                allowDefaultStdlibLibrary: false
            )
            #expect(options.includeStdlib == !useArtifact)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "PLUS\n3\n")
            #expect(result.stderr.isEmpty)
        }
    }
}

@Suite
struct CodegenRuntimeSupportHashTests {
    @Test
    func runtimeIdentifierHashKeepsItsUnpaddedFormat() {
        let value = CodegenRuntimeSupport.stableFNV1a64Hex("leading-zero-200")

        #expect(value == "fc5ecb561a3e7f9")
        #expect(value.count == 15)
    }
}

@Suite("Default mask layout planner")
struct DefaultMaskLayoutPlannerTests {
    @Test("indices 31 and 32 sit on either side of the first word boundary")
    func firstWordBoundaryPositions() {
        let layout = LeanDefaultMaskLayoutPlanner.authoritativeLayout(paramCount: 96, indices: 96)
        #expect(layout.wordCount == 3)
        #expect(layout.positions[31].word == 0)
        #expect(layout.positions[31].bit == 31)
        #expect(layout.positions[32].word == 1)
        #expect(layout.positions[32].bit == 0)
    }

    @Test("word count covers exactly the parameter indices")
    func wordCountShape() {
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 31) == 1)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 32) == 1)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 33) == 2)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 0) == 0)
    }
}

@Suite("Flat string argument expansion planner")
struct FlatStringArgumentPlannerTests {
    @Test("String fields are consecutive in ABI order and singles keep order")
    func structuralProperties() {
        let plan = LeanFlatStringArgumentPlanner.expansionPlan(isString: [true, false, true]) ?? []
        #expect(plan == [
            .field(0, 0), .field(0, 1), .field(0, 2), .field(0, 3),
            .single(1),
            .field(2, 0), .field(2, 1), .field(2, 2), .field(2, 3),
        ])
        let singles = plan.compactMap { slot -> Int? in
            if case let .single(argument) = slot { return argument }
            return nil
        }
        #expect(singles == [1])
        #expect((LeanFlatStringArgumentPlanner.expansionPlan(isString: []) ?? []).isEmpty)
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(FlatStringArgumentInput(words: [1, 1]))
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.output.isEmpty == false)
    }

}
