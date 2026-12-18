import Testing
@testable import CompilerCore

@Suite("Suppression range planner")
struct SuppressionRangePlannerTests {
    private typealias Entry = LeanSuppressionRangePlanner.Entry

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

}
