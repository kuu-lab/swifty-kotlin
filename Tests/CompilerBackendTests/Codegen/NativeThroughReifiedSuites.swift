#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeVTableRootABIMigrationTests {
    private func candidate(
        slot: Int,
        distance: Int?,
        symbol: Int32,
        hasRecoverableABI: Bool = true
    ) -> NativeVTableRootABICandidate {
        NativeVTableRootABICandidate(
            slot: slot,
            nominalDistance: distance,
            symbol: SymbolID(rawValue: symbol),
            hasRecoverableABI: hasRecoverableABI
        )
    }

    @Test
    func selectionPreservesSignedInputRejectionAndMaximumDistance() {
        let eligible = candidate(slot: 0, distance: 0, symbol: 0)
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: -1, candidates: [eligible]) == nil)
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 0, candidates: []) == nil)
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 0, candidates: [eligible]) == 0)
        for invalid in [
            candidate(slot: -1, distance: 0, symbol: 0),
            candidate(slot: 0, distance: -1, symbol: 0),
            candidate(slot: 0, distance: 0, symbol: -1),
            candidate(slot: 1, distance: -1, symbol: 0),
            candidate(slot: 1, distance: 0, symbol: -1),
        ] {
            #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 0, candidates: [eligible, invalid]) == nil)
        }
        let boundary = [
            candidate(slot: Int.max, distance: Int.max - 1, symbol: Int32.max),
            candidate(slot: Int.max, distance: Int.max, symbol: 0),
            candidate(slot: Int.max, distance: Int.max, symbol: Int32.max),
        ]
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: Int.max, candidates: boundary) == 2)
    }

    @Test
    func slotABIPresenceAndSymbolIDBreakTies() {
        let candidates = [
            candidate(slot: 4, distance: 3, symbol: 8),
            candidate(slot: 5, distance: 9, symbol: 100),
            candidate(slot: 4, distance: nil, symbol: 101),
            candidate(slot: 4, distance: 9, symbol: 102, hasRecoverableABI: false),
            candidate(slot: 4, distance: 3, symbol: 9),
        ]
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 4, candidates: candidates) == 4)
    }

    @Test
    func noEligibleCandidateLeavesTheCallSiteFallbackToSwift() {
        let candidates = [
            candidate(slot: 5, distance: 2, symbol: 1),
            candidate(slot: 4, distance: 4, symbol: 2, hasRecoverableABI: false),
            candidate(slot: 4, distance: nil, symbol: 3),
        ]
        #expect(NativeVTableRootABIPlanner.selectionIndex(slot: 4, candidates: candidates) == nil)
    }
}

@Suite
struct ObjectQualifiedNestedConstructorCodegenTests {
    @Test(arguments: [0, 2], [false])
    func executesConstructorsWithoutInitializingQualifier(optimization: Int, stdlibFromSource: Bool) throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/object_qualified_nested_constructor.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "ObjectQualifiedNestedConstructor",
            expected: "7\n11\n13\n17\n19\n0\n41\n1\n23\n35\n",
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            allowDefaultStdlibLibrary: !stdlibFromSource
        )
    }
}

struct ReifiedTypeTokenCaptureCodegenTests {
    @Test(arguments: [0, 2])
    func nestedReifiedArgumentSurvivesLambdaCapture(optimization: Int) throws {
        let source = """
        class Box<T>
        inline fun <reified U> matches(value: Any?): Boolean = value is U
        fun <T> invoke(block: () -> T): T = block()
        inline fun <reified T> throughLambda(value: Any?): Boolean = invoke { matches<Box<T>>(value) }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let objectPath = outputBase + ".o"
            defer { try? FileManager.default.removeItem(atPath: objectPath) }

            let options = CompilerOptions(
                moduleName: "ReifiedTypeTokenCapture",
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .object,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let result = makeTestDriver().runForTesting(options: options)
            try assertCompilationSucceeded(result)
            #expect(FileManager.default.fileExists(atPath: objectPath))
        }
    }
}
#endif
