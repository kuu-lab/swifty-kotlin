@testable import CompilerCore
import Testing

@Suite
struct DiagnosticBudgetReleaseTests {
    @Test(arguments: [false, true])
    func removingOverflowNoticeAndRealDiagnosticsPreservesBudget(useRangeRemoval: Bool) throws {
        let engine = DiagnosticEngine(maxDiagnosticsPerFile: 2)
        let file = FileID(rawValue: 1)
        let other = FileID(rawValue: 2)
        let noticeCode = "KSWIFTK-PIPELINE-0005"
        func range(_ file: FileID, _ start: Int, _ end: Int) -> SourceRange {
            SourceRange(start: SourceLocation(file: file, offset: start),
                        end: SourceLocation(file: file, offset: end))
        }

        engine.error("E-KEEP", "keep", range: range(file, 0, 1))
        engine.error("E-OTHER", "other bucket", range: range(other, 0, 1))
        let checkpoint = engine.checkpoint()
        let kept = engine.diagnostics

        func emitRetryAndOverflow() {
            engine.error("E-RETRY", "retry", range: range(file, 2, 3))
            engine.warning("W-DROP", "warning overflow", range: range(file, 4, 5))
            engine.error("E-DROP", "error overflow", range: range(file, 5, 6))
        }
        emitRetryAndOverflow()
        let first = engine.diagnostics
        try #require(first.count == 4)
        #expect(first.map(\.code) == ["E-KEEP", "E-OTHER", "E-RETRY", noticeCode])
        #expect(first.last?.severity == .error)
        #expect(first.last?.primaryRange == range(file, 5, 6))

        // A notice is not a real diagnostic budget slot. Removing only it
        // must keep the bucket full and allow the same notice to be recreated.
        if useRangeRemoval {
            #expect(engine.removeErrorDiagnostics(containedIn: range(file, 5, 6)) == [first[3]])
        } else {
            engine.truncate(to: first.count - 1)
        }
        #expect(engine.diagnostics == Array(first.dropLast()))
        engine.error("E-DROP", "error overflow", range: range(file, 5, 6))
        #expect(engine.diagnostics == first)

        // The retry diagnostic really occupies a slot. Removing it and the
        // notice restores one slot, clears dedup state and keeps the other file.
        if useRangeRemoval {
            #expect(engine.removeErrorDiagnostics(containedIn: range(file, 2, 6)) == Array(first.suffix(2)))
        } else {
            engine.truncate(to: checkpoint)
        }
        #expect(engine.diagnostics == kept)
        emitRetryAndOverflow()
        #expect(engine.diagnostics == first)

        // An independent file still has exactly one free real slot.
        engine.info("I-OTHER", "one free slot", range: range(other, 2, 3))
        engine.error("E-OTHER-DROP", "other overflow", range: range(other, 4, 5))
        #expect(engine.diagnostics.map(\.code) == first.map(\.code) + ["I-OTHER", noticeCode])
        #expect(engine.diagnostics.last?.primaryRange == range(other, 4, 5))
    }
}
