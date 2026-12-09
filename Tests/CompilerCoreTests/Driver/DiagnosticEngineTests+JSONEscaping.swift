#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension DiagnosticEngineTests {
    @Test
    func testRenderJSONPreservesEscapeBytes() throws {
        let controls = String((0..<32).map { Character(Unicode.Scalar($0)!) })
        let value = controls + "\"\\/é/e\u{301}/日本語/😀/\u{2028}\u{2029}"
        let escapedControls = #"\u0000\u0001\u0002\u0003\u0004\u0005\u0006\u0007\b\t\n\u000B\f\r\u000E\u000F"#
            + #"\u0010\u0011\u0012\u0013\u0014\u0015\u0016\u0017\u0018\u0019\u001A\u001B\u001C\u001D\u001E\u001F"#
        let quoted = "\"" + escapedControls + #"\"\\/"# + "é/e\u{301}/日本語/😀/\u{2028}\u{2029}\""
        let leanQuoted = try #require(LeanParser.quoteDiagnosticJSON(value))
        #expect(leanQuoted.utf8.elementsEqual(quoted.utf8))
        #expect(LeanParser.quoteDiagnosticJSON("") == "\"\"")

        let sourceManager = SourceManager()
        let file = sourceManager.addFile(path: value, contents: Data("x".utf8))
        let range = SourceRange(
            start: SourceLocation(file: file, offset: 0),
            end: SourceLocation(file: file, offset: 1)
        )
        let engine = DiagnosticEngine()
        engine.emit(Diagnostic(
            severity: .error,
            code: "E-\(value)",
            message: value,
            primaryRange: range,
            secondaryRanges: [range],
            codeActions: [
                DiagnosticCodeAction(
                    title: value,
                    kind: value,
                    edits: [DiagnosticTextEdit(range: range, newText: value)]
                ),
            ]
        ))

        let json = engine.renderJSON(sourceManager)
        let jsonRange = #"{ "start": { "line": 0, "character": 0 }, "end": { "line": 0, "character": 1 } }"#
        let expected = """
        {
          "version": 1,
          "diagnostics": [
            {
              "file": \(quoted),
              "range": {
                "start": { "line": 0, "character": 0 },
                "end": { "line": 0, "character": 1 }
              },
              "severity": 1,
              "severityLabel": "error",
              "code": "E-\(quoted.dropFirst()),
              "source": "kswiftk",
              "message": \(quoted),
              "codeActions": [{ "title": \(quoted), "kind": \(quoted), "edits": [{ "range": \(jsonRange), "newText": \(quoted) }] }],
                      "relatedInformation": [{ "location": { "uri": \(quoted), "range": \(jsonRange) }, "message": "related location" }]
            }
          ]
        }
        """
        #expect(json.utf8.elementsEqual(expected.utf8))
    }
}
#endif
