@testable import CompilerCore
import Testing

@Suite
struct CoroutineLauncherLambdaLeanMigrationTests {
    private static let kotlinX: UInt64 = 1
    private static let coroutines: UInt64 = 2
    private static let flowPackage: UInt64 = 3
    private static let channelsPackage: UInt64 = 4
    private static let testPackage: UInt64 = 5
    private static let channelFlow: UInt64 = 6
    private static let callbackFlow: UInt64 = 7
    private static let produce: UInt64 = 8
    private static let actor: UInt64 = 9
    private static let runTest: UInt64 = 10

    private func row(
        symbolName: UInt64,
        kindIsFunction: Bool = true,
        sourceBacked: Bool = true,
        hasFile: Bool = true,
        fileBundledStdlib: Bool = true,
        importedStdlib: Bool = false,
        externalLink: UInt64 = 0,
        fqLength: UInt64 = 4,
        fq: (UInt64, UInt64, UInt64, UInt64),
        argIsLambdaLiteral: Bool = true
    ) -> CoroutineLauncherLambdaInput {
        CoroutineLauncherLambdaInput(
            symbolName: symbolName,
            kindIsFunction: kindIsFunction,
            sourceBacked: sourceBacked,
            hasFile: hasFile,
            fileBundledStdlib: fileBundledStdlib,
            importedStdlib: importedStdlib,
            externalLink: externalLink,
            fqLength: fqLength,
            fq0: fq.0,
            fq1: fq.1,
            fq2: fq.2,
            fq3: fq.3,
            kotlinX: Self.kotlinX,
            coroutines: Self.coroutines,
            flowPackage: Self.flowPackage,
            channelsPackage: Self.channelsPackage,
            testPackage: Self.testPackage,
            channelFlowName: Self.channelFlow,
            callbackFlowName: Self.callbackFlow,
            produceName: Self.produce,
            actorName: Self.actor,
            runTestName: Self.runTest,
            argIsLambdaLiteral: argIsLambdaLiteral
        )
    }

    private func flowFq(_ name: UInt64) -> (UInt64, UInt64, UInt64, UInt64) {
        (Self.kotlinX, Self.coroutines, Self.flowPackage, name)
    }

    private func channelsFq(_ name: UInt64) -> (UInt64, UInt64, UInt64, UInt64) {
        (Self.kotlinX, Self.coroutines, Self.channelsPackage, name)
    }

    private func testFq(_ name: UInt64) -> (UInt64, UInt64, UInt64, UInt64) {
        (Self.kotlinX, Self.coroutines, Self.testPackage, name)
    }

    private func verdicts(_ rows: [CoroutineLauncherLambdaInput]) throws -> [CoroutineLauncherLambdaResult] {
        try #require(LeanParser.coroutineLauncherLambdaMarks(rows))
    }

    @Test("Every launcher builder with its exact combination marks lambda arguments")
    func positiveMatrix() throws {
        let rows = [
            row(symbolName: Self.channelFlow, externalLink: 1, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.callbackFlow, externalLink: 2, fq: flowFq(Self.callbackFlow)),
            row(symbolName: Self.produce, fq: channelsFq(Self.produce)),
            row(symbolName: Self.actor, fq: channelsFq(Self.actor)),
            row(symbolName: Self.runTest, externalLink: 3, fq: testFq(Self.runTest)),
        ]
        for (index, result) in try verdicts(rows).enumerated() {
            #expect(result.builderEligible, "row \(index) lost eligibility")
            #expect(result.mark, "row \(index) lost the launcher mark")
        }
    }

    @Test("produce and actor ignore the external link")
    func linkIndependentChannelsBuilders() throws {
        for link: UInt64 in [0, 1, 2, 3, 4] {
            let results = try verdicts([
                row(symbolName: Self.produce, externalLink: link, fq: channelsFq(Self.produce)),
                row(symbolName: Self.actor, externalLink: link, fq: channelsFq(Self.actor)),
            ])
            #expect(results.map(\.builderEligible) == [true, true], "link \(link) changed channels builder eligibility")
        }
    }

    @Test("Imported stdlib provenance substitutes for a missing file origin")
    func importedStdlibProvenance() throws {
        let imported = try verdicts([
            row(symbolName: Self.produce, hasFile: false, importedStdlib: true, fq: channelsFq(Self.produce))
        ])
        #expect(imported.first?.builderEligible == true)
        let userRecord = try verdicts([
            row(symbolName: Self.produce, hasFile: false, importedStdlib: false, fq: channelsFq(Self.produce))
        ])
        #expect(userRecord.first?.builderEligible == false)
    }

    @Test("Non-lambda arguments are never marked even for eligible builders")
    func lambdaShapeGate() throws {
        let results = try verdicts([
            row(symbolName: Self.channelFlow, externalLink: 1, fq: flowFq(Self.channelFlow), argIsLambdaLiteral: false)
        ])
        #expect(results.first?.builderEligible == true)
        #expect(results.first?.mark == false)
    }

    @Test("Same-named user functions are never marked")
    func sameNamedUserFunctions() throws {
        let results = try verdicts([
            row(symbolName: Self.channelFlow, fileBundledStdlib: false, externalLink: 1, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.produce, fileBundledStdlib: false, fq: channelsFq(Self.produce)),
            row(symbolName: Self.runTest, fileBundledStdlib: false, externalLink: 3, fq: testFq(Self.runTest)),
        ])
        for (index, result) in results.enumerated() {
            #expect(!result.builderEligible, "row \(index) marked a user shadow")
            #expect(!result.mark, "row \(index) marked a user shadow lambda")
        }
    }

    @Test("Link-checked callees require their exact external link")
    func linkCheckedBuilders() throws {
        let rows = [
            row(symbolName: Self.channelFlow, externalLink: 0, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.channelFlow, externalLink: 2, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.channelFlow, externalLink: 4, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.callbackFlow, externalLink: 1, fq: flowFq(Self.callbackFlow)),
            row(symbolName: Self.runTest, externalLink: 0, fq: testFq(Self.runTest)),
            row(symbolName: Self.runTest, externalLink: 4, fq: testFq(Self.runTest)),
        ]
        #expect(try verdicts(rows).allSatisfy { !$0.builderEligible })
    }

    @Test("Wrong fully qualified name shapes never match")
    func fqNameGate() throws {
        let rows = [
            row(symbolName: Self.channelFlow, externalLink: 1, fqLength: 5, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.channelFlow, externalLink: 1, fqLength: 3, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.channelFlow, externalLink: 1, fq: channelsFq(Self.channelFlow)),
            row(symbolName: Self.produce, fq: flowFq(Self.produce)),
            row(symbolName: Self.channelFlow, externalLink: 1, fq: flowFq(Self.callbackFlow)),
            row(symbolName: Self.channelFlow, externalLink: 1, fq: (99, Self.coroutines, Self.flowPackage, Self.channelFlow)),
            row(symbolName: 99, externalLink: 1, fq: flowFq(99)),
        ]
        #expect(try verdicts(rows).allSatisfy { !$0.builderEligible && !$0.mark })
    }

    @Test("Kind and provenance gates reject non-functions and non-source-backed symbols")
    func kindAndProvenanceGates() throws {
        let rows = [
            row(symbolName: Self.channelFlow, kindIsFunction: false, externalLink: 1, fq: flowFq(Self.channelFlow)),
            row(symbolName: Self.channelFlow, sourceBacked: false, externalLink: 1, fq: flowFq(Self.channelFlow)),
        ]
        #expect(try verdicts(rows).allSatisfy { !$0.builderEligible })
    }

    @Test("One batch row per argument yields independent verdicts in order")
    func batchedRows() throws {
        let builderRow = { lambda in
            row(symbolName: Self.channelFlow, externalLink: 1, fq: flowFq(Self.channelFlow), argIsLambdaLiteral: lambda)
        }
        let results = try verdicts([builderRow(true), builderRow(false), builderRow(true)])
        #expect(results.map(\.mark) == [true, false, true])
        #expect(results.map(\.builderEligible) == [true, true, true])
    }
}
