import Testing
@testable import CompilerCore

@Suite("Suppression range planner")
struct SuppressionRangePlannerTests {
    private typealias Entry = LeanSuppressionRangePlanner.Entry

    private func entry(file: Int, start: Int, end: Int, constraint: UInt64 = 0) -> Entry {
        Entry(file: file, startOffset: start, endOffset: end, severityConstraint: constraint)
    }

    @Test("Authoritative decision matches fallback across the position/severity matrix")
    func parityWithFallback() {
        var checked = 0
        for fileDelta in [-1, 0, 1] {
            for startDelta in [-5, 0, 5] {
                for endDelta in [-5, 0, 5] {
                    for constraint in [UInt64(0), 1, 2] {
                        for severity in [UInt64(1), 2] {
                            let entries = [
                                entry(file: 10, start: 100, end: 200, constraint: constraint),
                                entry(file: 11, start: 0, end: 1000),
                            ]
                            let queryFile = 10 + fileDelta
                            let queryStart = 150 + startDelta
                            let queryEnd = 150 + endDelta
                            let lean = LeanSuppressionRangePlanner.applies(
                                entries: entries, queryFile: queryFile, queryStart: queryStart, queryEnd: queryEnd, querySeverity: severity
                            )
                            let legacy = LeanSuppressionRangePlanner.fallback(
                                entries: entries, queryFile: queryFile, queryStart: queryStart, queryEnd: queryEnd, querySeverity: severity
                            )
                            #expect(lean == legacy, "file \(queryFile) start \(queryStart) end \(queryEnd) constraint \(constraint) sev \(severity)")
                            checked += 1
                        }
                    }
                }
            }
        }
        #expect(checked == 162)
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
        #expect(result?.valid == 1)
        #expect(result?.suppressed == 1)
        // outside the entry range -> not suppressed
        let outside = SuppressionRangeInput(words: [1, 3, 40, 50, 1, 3, 5, 30, 1])
        #expect(LeanParser.runScan(outside)?.suppressed == 0)
        // wrong word count -> invalid
        let malformed = SuppressionRangeInput(words: [1, 3, 10, 20])
        #expect(LeanParser.runScan(malformed)?.valid == 0)
    }

}

private extension LeanSuppressionRangePlanner {
    static func fallback(entries: [Entry], queryFile: Int, queryStart: Int, queryEnd: Int, querySeverity: UInt64) -> Bool {
        entries.contains { entry in
            entry.file == queryFile
                && entry.startOffset <= queryStart
                && queryEnd <= entry.endOffset
                && (entry.severityConstraint == 0 || entry.severityConstraint == querySeverity)
        }
    }
}
