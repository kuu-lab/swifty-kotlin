@testable import CompilerCore
import Testing

@Suite
struct DiagnosticSeverityEmissionTests {
    @Test(arguments: [DiagnosticSeverity.error, .warning, .note, .info])
    func convenienceEmitPreservesExactDiagnosticAndDefaults(_ severity: DiagnosticSeverity) {
        let engine = DiagnosticEngine()
        let direct = DiagnosticEngine()
        let file = FileID(rawValue: 7)
        let range = SourceRange(
            start: SourceLocation(file: file, offset: 2),
            end: SourceLocation(file: file, offset: 9)
        )
        let actions = [
            DiagnosticCodeAction(title: "Fix β", kind: "quickfix"),
            DiagnosticCodeAction(title: "Replace", edits: [DiagnosticTextEdit(range: range, newText: "新")]),
        ]

        func emit(_ code: String, message: String, range: SourceRange?, actions: [DiagnosticCodeAction]?) {
            switch severity {
            case .error:
                if let actions { engine.error(code, message, range: range, codeActions: actions) }
                else { engine.error(code, message, range: range) }
            case .warning:
                if let actions { engine.warning(code, message, range: range, codeActions: actions) }
                else { engine.warning(code, message, range: range) }
            case .note:
                if let actions { engine.note(code, message, range: range, codeActions: actions) }
                else { engine.note(code, message, range: range) }
            case .info:
                if let actions { engine.info(code, message, range: range, codeActions: actions) }
                else { engine.info(code, message, range: range) }
            }
            direct.emit(Diagnostic(
                severity: severity, code: code, message: message, primaryRange: range,
                secondaryRanges: [], codeActions: actions ?? []
            ))
        }

        emit("TEST-RANGED", message: "Unicode 診断", range: range, actions: actions)
        emit("TEST-NIL", message: "no range", range: nil, actions: actions)
        emit("TEST-DEFAULT", message: "default actions", range: range, actions: nil)
        emit("TEST-DEFAULT", message: "default actions", range: range, actions: nil)
        emit("TEST-EMPTY", message: "explicit empty actions", range: nil, actions: [])
        #expect(engine.diagnostics == direct.diagnostics)
        #expect(engine.diagnostics.map(\.code) == ["TEST-RANGED", "TEST-NIL", "TEST-DEFAULT", "TEST-EMPTY"])
        #expect(engine.diagnostics.map(\.severity) == Array(repeating: severity, count: 4))
        #expect(engine.diagnostics.map(\.primaryRange) == [range, nil, range, nil])
        #expect(engine.diagnostics.map(\.codeActions) == [actions, actions, [], []])
        #expect(engine.diagnostics.allSatisfy { $0.secondaryRanges.isEmpty })
    }
}
