#if canImport(Testing)
import CompilerCore
@testable import LSPServer
import Testing

@Suite("LSP.CodeActionFiltering")
struct CodeActionFilteringTests {
    @Test
    func cursorAtSharedEndpointKeepsDiagnosticAndActionOrder() throws {
        let fixture = try Fixture()
        let boundary = LSPPosition(line: 0, character: 7)
        let request = LSPRange(start: boundary, end: boundary)
        let all = ["Extract", "Organize", "Extract again", "Other refactor", "Combining dot", "Quick fix"]

        #expect(fixture.titles(at: request, only: nil) == all)
        #expect(fixture.titles(at: request, only: []) == all)
        #expect(fixture.titles(
            at: request, only: ["quickfix", "refactor", "refactor.extract", "refactor"]
        ) == ["Extract", "Extract again", "Quick fix"])
        #expect(fixture.titles(at: request, only: ["refactor.extract.deep"]).isEmpty)
    }

    @Test
    func diagnosticContextMatchesCodeAndFullRangeOnce() throws {
        let fixture = try Fixture()
        let current = try #require(DiagnosticsFeature.lspDiagnostics(for: fixture.analysis).first {
            $0.code == "Test-é"
        })
        let request = LSPRange(
            start: LSPPosition(line: 0, character: 0),
            end: LSPPosition(line: 1, character: 6)
        )

        var reported = current
        reported.code = "Test-e\u{301}"
        reported.message = "Client message"
        reported.severity = nil
        reported.source = nil
        #expect(fixture.titles(
            at: request, diagnostics: [reported, reported], only: ["refactor.extract"]
        ) == ["Extract", "Extract again"])

        var wrongCode = current
        wrongCode.code = nil
        var wrongRange = current
        wrongRange.range.end = LSPPosition(line: 1, character: 3)
        #expect(fixture.titles(at: request, diagnostics: [wrongCode, wrongRange], only: nil).isEmpty)

        wrongRange.range.end = LSPPosition(line: -1, character: .min)
        #expect(fixture.titles(at: request, diagnostics: [wrongRange], only: nil).isEmpty)
    }

    @Test
    func kindMatchingUsesCanonicalEqualityAndGraphemeBoundaries() throws {
        let fixture = try Fixture()
        let request = LSPRange(
            start: LSPPosition(line: 0, character: 0),
            end: LSPPosition(line: 1, character: 6)
        )

        #expect(fixture.titles(at: request, only: ["re\u{301}factor"]) == ["Unicode exact", "Unicode child"])
        #expect(fixture.titles(at: request, only: ["refactor"]) == ["Extract", "Extract again"])
        #expect(fixture.titles(at: request, only: [""]) == ["Empty kind", "Leading dot"])
    }

    private struct Fixture {
        let analysis: Analyzer.Analysis

        init() throws {
            let uri = "file:///tmp/LSPCodeActionSelection.kt"
            let document = Analyzer().analyze(uri: uri, text: "// abcdef\n// ghijkl\n")
            let fileID = try #require(document.fileID)

            func diagnostic(
                _ code: String, at offsets: ClosedRange<Int>, actions: [(String, String)]
            ) -> Diagnostic {
                let range = SourceRange(
                    start: SourceLocation(file: fileID, offset: offsets.lowerBound),
                    end: SourceLocation(file: fileID, offset: offsets.upperBound)
                )
                return Diagnostic(
                    severity: .warning,
                    code: code,
                    message: code,
                    primaryRange: range,
                    secondaryRanges: [],
                    codeActions: actions.map { title, kind in
                        DiagnosticCodeAction(
                            title: title,
                            kind: kind,
                            edits: [DiagnosticTextEdit(range: range, newText: title)]
                        )
                    }
                )
            }

            let diagnostics = [
                diagnostic("Test-é", at: 7 ... 12, actions: [
                    ("Extract", "refactor.extract"),
                    ("Organize", "source.organizeImports"),
                    ("Extract again", "refactor.extract"),
                    ("Other refactor", "refactoring.extract"),
                    ("Combining dot", "refactor.\u{301}child"),
                ]),
                diagnostic("Test-right", at: 13 ... 16, actions: [
                    ("Unicode exact", "réfactor"),
                    ("Unicode child", "réfactor.extract"),
                    ("Empty kind", ""),
                    ("Leading dot", ".child"),
                ]),
                diagnostic("Test-left", at: 3 ... 7, actions: [("Quick fix", "quickfix")]),
            ]
            analysis = Analyzer.Analysis(
                uri: uri,
                path: document.path,
                result: FrontendResult(context: document.context, diagnostics: diagnostics),
                fileID: fileID
            )
        }

        func titles(at range: LSPRange, diagnostics: [LSPDiagnostic] = [], only: [String]?) -> [String] {
            CodeActionFeature.codeActions(
                for: analysis,
                params: CodeActionParams(
                    textDocument: TextDocumentIdentifier(uri: analysis.uri),
                    range: range,
                    context: CodeActionContext(diagnostics: diagnostics, only: only)
                )
            ).map(\.title)
        }
    }
}
#endif
