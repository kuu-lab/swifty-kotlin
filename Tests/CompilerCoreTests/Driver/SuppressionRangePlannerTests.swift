import Testing
@testable import CompilerCore

@Suite("Suppression range planner")
struct SuppressionRangePlannerTests {
    private typealias Entry = LeanSuppressionRangePlanner.Entry

    private func entry(file: Int, start: Int, end: Int, constraint: UInt64 = 0) -> Entry {
        Entry(file: file, startOffset: start, endOffset: end, severityConstraint: constraint)
    }

    @Test("Cross-file entries never suppress; containment and severity constraints hold")
    func structuralProperties() {
        // Another file with a huge range does not suppress.
        #expect(!LeanSuppressionRangePlanner.applies(
            entries: [entry(file: 99, start: 0, end: 10000)],
            queryFile: 10, queryStart: 100, queryEnd: 150, querySeverity: 1
        ))
        // Same file, fully contained, unconstrained: suppresses.
        #expect(LeanSuppressionRangePlanner.applies(
            entries: [entry(file: 10, start: 100, end: 200)],
            queryFile: 10, queryStart: 110, queryEnd: 190, querySeverity: 1
        ))
        // Start outside the entry range: no suppression.
        #expect(!LeanSuppressionRangePlanner.applies(
            entries: [entry(file: 10, start: 100, end: 200)],
            queryFile: 10, queryStart: 50, queryEnd: 150, querySeverity: 1
        ))
        // End outside: no suppression.
        #expect(!LeanSuppressionRangePlanner.applies(
            entries: [entry(file: 10, start: 100, end: 200)],
            queryFile: 10, queryStart: 110, queryEnd: 250, querySeverity: 1
        ))
        // Severity constraint mismatch: no suppression; match: suppression.
        #expect(!LeanSuppressionRangePlanner.applies(
            entries: [entry(file: 10, start: 100, end: 200, constraint: 1)],
            queryFile: 10, queryStart: 110, queryEnd: 190, querySeverity: 2
        ))
        #expect(LeanSuppressionRangePlanner.applies(
            entries: [entry(file: 10, start: 100, end: 200, constraint: 2)],
            queryFile: 10, queryStart: 110, queryEnd: 190, querySeverity: 2
        ))
        // Empty entries never suppress.
        #expect(!LeanSuppressionRangePlanner.applies(
            entries: [], queryFile: 10, queryStart: 110, queryEnd: 190, querySeverity: 1
        ))
    }

    @Test("DiagnosticEngine honors the suppression decision through the production path")
    func engineIntegration() {
        let engine = DiagnosticEngine()
        let file = FileID(rawValue: 7)
        engine.addSuppression(code: "KSWIFTK-SEMA-BOUND", range: SourceRange(
            start: SourceLocation(file: file, offset: 0),
            end: SourceLocation(file: file, offset: 1000)
        ))
        let inside = SourceRange(start: SourceLocation(file: file, offset: 100), end: SourceLocation(file: file, offset: 200))
        let outside = SourceRange(start: SourceLocation(file: file, offset: 2000), end: SourceLocation(file: file, offset: 2100))
        let otherFile = SourceRange(start: SourceLocation(file: FileID(rawValue: 8), offset: 100), end: SourceLocation(file: FileID(rawValue: 8), offset: 200))
        #expect(engine.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: inside, severity: .warning))
        #expect(!engine.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: outside, severity: .warning))
        #expect(!engine.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: otherFile, severity: .warning))
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // count=1, query file 3 start 10 end 20 severity 1; entry file 3 range 5...30 constraint 1 -> suppressed
        let input = SuppressionRangeInput(words: [1, 3, 10, 20, 1, 3, 5, 30, 1])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == true)
        #expect(result?.suppressed == true)
        // outside the entry range -> not suppressed
        let outside = SuppressionRangeInput(words: [1, 3, 40, 50, 1, 3, 5, 30, 1])
        #expect(LeanParser.runScan(outside)?.suppressed == false)
        // wrong word count -> invalid
        let malformed = SuppressionRangeInput(words: [1, 3, 10, 20])
        #expect(LeanParser.runScan(malformed)?.valid == false)
    }

}
