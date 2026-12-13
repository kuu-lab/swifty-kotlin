#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension DiagnosticEngineTests {
    @Test(arguments: [DiagnosticSeverity.warning, .note, .info])
    func testOverflowNoticeKeepsItsFirstRangeUntilPromotedAndCanBeRecreated(
        firstDroppedSeverity: DiagnosticSeverity
    ) throws {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 1)
        let file = FileID(rawValue: 1)
        let otherFile = FileID(rawValue: 2)
        let firstDroppedRange = makeRange(file: file, start: 1, end: 2)
        let firstErrorRange = makeRange(file: file, start: 3, end: 4)

        engine.warning("W-0", "stored", range: makeRange(file: file))
        let checkpoint = engine.checkpoint()
        engine.emit(Diagnostic(
            severity: firstDroppedSeverity, code: "D-1", message: "first dropped",
            primaryRange: firstDroppedRange, secondaryRanges: []
        ))
        engine.warning("W-2", "second dropped", range: makeRange(file: file, start: 2, end: 3))
        let initialNotice = try #require(engine.diagnostics.last)
        #expect(initialNotice.code == "KSWIFTK-PIPELINE-0005")
        #expect(initialNotice.severity == firstDroppedSeverity)
        #expect(initialNotice.primaryRange == firstDroppedRange)

        let checkpointWithNotice = engine.checkpoint()
        engine.info("I-OTHER", "stored in another file", range: makeRange(file: otherFile))
        engine.error("E-3", "first dropped error", range: firstErrorRange)
        engine.error("E-4", "later dropped error", range: makeRange(file: file, start: 4, end: 5))
        let promoted = engine.diagnostics
        try #require(promoted.count == 3)
        #expect(promoted.map(\.code) == ["W-0", initialNotice.code, "I-OTHER"])
        #expect(promoted[1].severity == .error)
        #expect(promoted[1].primaryRange == firstErrorRange)
        #expect(engine.hasError)

        engine.rollback(to: checkpointWithNotice)
        #expect(engine.diagnostics == Array(promoted.prefix(2)))

        engine.rollback(to: checkpoint)
        #expect(engine.diagnostics.map(\.code) == ["W-0"])
        #expect(!engine.hasError)
        engine.error("E-3", "first dropped error", range: firstErrorRange)
        #expect(engine.diagnostics == Array(promoted.prefix(2)))
    }
}
#endif
