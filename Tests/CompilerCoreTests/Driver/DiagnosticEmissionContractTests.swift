@testable import CompilerCore
import Foundation
import Testing

@Suite
struct DiagnosticJSONRangeTests {
    @Test
    func editAndRelatedRangeJSONPreserveUTF16AndExactWireBytes() {
        let sources = SourceManager()
        let first = sources.addFile(path: "main.kt", contents: Data("A😀é\nB𐐷Z\n".utf8))
        let second = sources.addFile(path: "other\"file.kt", contents: Data("😀X\n".utf8))
        func range(_ file: FileID, _ start: Int, _ end: Int) -> SourceRange {
            SourceRange(start: SourceLocation(file: file, offset: start),
                        end: SourceLocation(file: file, offset: end))
        }
        let primary = range(first, 1, 5)
        let edits = [
            DiagnosticTextEdit(range: primary, newText: "x\n\""),
            DiagnosticTextEdit(range: range(first, 9, 13), newText: ""),
        ]
        let engine = DiagnosticEngine()
        engine.emit(Diagnostic(
            severity: .error, code: "TEST-RANGE", message: "message",
            primaryRange: primary, secondaryRanges: [range(second, 0, 4), range(first, 5, 7)],
            codeActions: [DiagnosticCodeAction(title: "Fix \"quoted\"", edits: edits)]
        ))

        // Primary range preserves its historical scalar-column schema; edits
        // and related locations use LSP UTF-16 positions (non-BMP width 2).
        let expected = #"""
        {
          "version": 1,
          "diagnostics": [
            {
              "file": "main.kt",
              "range": {
                "start": { "line": 0, "character": 1 },
                "end": { "line": 0, "character": 2 }
              },
              "severity": 1,
              "severityLabel": "error",
              "code": "TEST-RANGE",
              "source": "kswiftk",
              "message": "message",
              "codeActions": [{ "title": "Fix \"quoted\"", "kind": "quickfix", "edits": [{ "range": { "start": { "line": 0, "character": 1 }, "end": { "line": 0, "character": 3 } }, "newText": "x\n\"" }, { "range": { "start": { "line": 1, "character": 1 }, "end": { "line": 1, "character": 3 } }, "newText": "" }] }],
                      "relatedInformation": [{ "location": { "uri": "other\"file.kt", "range": { "start": { "line": 0, "character": 0 }, "end": { "line": 0, "character": 2 } } }, "message": "related location" }, { "location": { "uri": "main.kt", "range": { "start": { "line": 0, "character": 3 }, "end": { "line": 0, "character": 4 } } }, "message": "related location" }]
            }
          ]
        }
        """#
        #expect(engine.renderJSON(sources).utf8.elementsEqual(expected.utf8))
    }
}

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
