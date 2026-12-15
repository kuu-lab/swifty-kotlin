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
        externalLink: LeanBindings.CoroutineLauncherLambda.LauncherLink = .none,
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

    private func testFq(_ name: UInt64) -> (UInt64, UInt64, UInt64, UInt64) {
        (Self.kotlinX, Self.coroutines, Self.testPackage, name)
    }

    private func verdicts(_ rows: [CoroutineLauncherLambdaInput]) throws -> [CoroutineLauncherLambdaResult] {
        try #require(LeanParser.coroutineLauncherLambdaMarks(rows))
    }

    @Test("Every launcher builder with its exact combination marks lambda arguments")
    func positiveMatrix() throws {
        let rows = [
            row(symbolName: Self.callbackFlow, externalLink: .callbackFlowCreate, fq: flowFq(Self.callbackFlow)),
            row(symbolName: Self.runTest, externalLink: .testRunBlocking, fq: testFq(Self.runTest)),
        ]
        for (index, result) in try verdicts(rows).enumerated() {
            #expect(result.builderEligible, "row \(index) lost eligibility")
            #expect(result.mark, "row \(index) lost the launcher mark")
        }
    }

    @Test("Link-checked callees require their exact external link")
    func linkCheckedBuilders() throws {
        let rows = [
            row(symbolName: Self.channelFlow, externalLink: .other, fq: flowFq(Self.channelFlow)),
        ]
        #expect(try verdicts(rows).allSatisfy { !$0.builderEligible })
    }

    @Test("One batch row per argument yields independent verdicts in order")
    func batchedRows() throws {
        let builderRow = { lambda in
            row(symbolName: Self.channelFlow, externalLink: .channelFlowCreate, fq: flowFq(Self.channelFlow), argIsLambdaLiteral: lambda)
        }
        let results = try verdicts([builderRow(true), builderRow(false), builderRow(true)])
        #expect(results.map(\.mark) == [true, false, true])
        #expect(results.map(\.builderEligible) == [true, true, true])
    }
}
