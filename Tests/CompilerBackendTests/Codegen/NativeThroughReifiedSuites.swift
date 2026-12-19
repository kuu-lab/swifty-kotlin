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
    @Test(arguments: [false, true])
    func executesConstructorsWithoutInitializingQualifier(stdlibFromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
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

    @Test func enclosingObjectThisIsAvailableInNestedSuperConstructorCall() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu_3560_nested_class_supercall_object_this.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "KUU3560NestedClassSupercallObjectThis",
            expected: "OK\n"
        )
    }
}

struct ReifiedTypeTokenCaptureCodegenTests {
    @Test
    func nestedReifiedArgumentSurvivesLambdaCapture() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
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
