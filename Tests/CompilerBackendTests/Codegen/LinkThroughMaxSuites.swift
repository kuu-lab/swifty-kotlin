@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkPhaseAutolinkStubReuseTests {
    @Test
    func testReusedLinkPhaseRecreatesStubAfterPreviousLinkRemovedItsDirectory() throws {
        let linuxTarget = TargetTriple(arch: "x86_64", vendor: "kswiftkstubtest", os: "linux-gnu", osVersion: nil)
        let linkPhase = LinkPhase()

        let firstStub = try #require(try linkPhase.emitSwiftAutolinkStubIfNeeded(target: linuxTarget))
        try FileManager.default.removeItem(atPath: URL(fileURLWithPath: firstStub).deletingLastPathComponent().path)

        let secondStub = try #require(try linkPhase.emitSwiftAutolinkStubIfNeeded(target: linuxTarget))
        defer {
            try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: secondStub).deletingLastPathComponent().path)
        }

        let contents = try String(contentsOfFile: secondStub, encoding: .utf8)
        #expect(contents.contains("_kswiftkRuntimeAutolinkAnchor"))
    }
}

#if os(macOS)
extension LinkPhaseIntegrationTests {
    @Test
    func linksAndRunsThroughClangWithCustomLibrariesAndQuotedOutputPath() throws {
        try withTemporaryFile(contents: "fun main() { println(42) }") { input in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let output = directory.appendingPathComponent("app with spaces").path
            let options = CompilerOptions(
                moduleName: "DirectClangLink", inputs: [input], outputPath: output,
                emit: .executable, libraryPaths: [directory.path], linkLibraries: ["sqlite3"],
                target: defaultTargetTriple()
            )
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            for _ in 0..<2 {
                timer.beginPhase("Link")
                try LinkPhase().run(ctx)
                timer.endPhase()
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.stdout == "42\n")
            }
            let second = try #require(timer.phaseRecords.last)
            #expect(second.subRecords.contains { $0.name == "Link/clang" })
            #expect(second.subRecords.contains { $0.name == "prelinkedObjects" })
            #expect(!second.subRecords.contains { $0.name == "Link/swiftc-plan" || $0.name == "Link/swiftc" })
        }
    }
}
#endif

@Suite("Max stack requirement planner")
struct MaxStackPlannerTests {
    @Test("Requirement covers the base and every argument width")
    func coverageProperties() {
        let requirement = LeanMaxStackPlanner.requirement(base: 3, widths: [2, 1, 2])
        #expect(requirement == 8)
        #expect(requirement >= 3)
        for width in [2, 1, 2] {
            #expect(requirement >= width)
        }
        #expect(LeanMaxStackPlanner.requirement(base: 0, widths: []) == 0)
        #expect(LeanMaxStackPlanner.requirement(base: 4, widths: []) == 4)
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        let input = MaxStackBoundInput(words: [3, 2, 1, 2])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.requirement == 6)
    }

}
