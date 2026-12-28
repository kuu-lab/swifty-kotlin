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
