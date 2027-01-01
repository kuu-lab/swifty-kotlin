#if canImport(Testing)
import CompilerCore
import Foundation
@testable import LSPServer
import Testing

@Suite("LSP.CodeActionFiltering")
struct CodeActionFilteringTests {
    @Test
    func cursorAtSharedEndpointKeepsDiagnosticAndActionOrder() {
        let fixture = Fixture()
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
        let fixture = Fixture()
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
    func kindMatchingUsesCanonicalEqualityAndGraphemeBoundaries() {
        let fixture = Fixture()
        let request = LSPRange(
            start: LSPPosition(line: 0, character: 0),
            end: LSPPosition(line: 1, character: 6)
        )

        #expect(fixture.titles(at: request, only: ["re\u{301}factor"]) == ["Unicode exact", "Unicode child"])
        #expect(fixture.titles(at: request, only: ["refactor"]) == ["Extract", "Extract again"])
        #expect(fixture.titles(at: request, only: [""]) == ["Empty kind", "Leading dot"])
    }

    @Test
    func validatesRequestCoordinatesBeforeResolvingSourceOffsets() {
        let fixture = Fixture()
        let origin = LSPPosition(line: 0, character: 0)
        let endpoint = LSPPosition(line: 2, character: 0)
        let valid = LSPRange(start: origin, end: endpoint)
        #expect(fixture.titles(at: valid, only: ["quickfix"]) == ["Quick fix"])

        let invalid = [
            LSPRange(start: LSPPosition(line: .min, character: 0), end: endpoint),
            LSPRange(start: origin, end: LSPPosition(line: 1, character: -1)),
            LSPRange(start: endpoint, end: origin),
            LSPRange(start: origin, end: LSPPosition(line: 2, character: 1)),
            LSPRange(start: origin, end: LSPPosition(line: .max, character: 0)),
        ]
        for request in invalid {
            #expect(fixture.titles(at: request, only: ["quickfix"]).isEmpty)
        }
    }

    @Test
    func emptySourceActionsAndInvalidRangesDoNotSuppressValidExplicitEdits() throws {
        let fixture = Fixture()
        let original = try #require(fixture.analysis.diagnostics.first)
        let range = try #require(original.primaryRange)
        let explicit = DiagnosticCodeAction(
            title: "Keep explicit edit", kind: "quickfix",
            edits: [DiagnosticTextEdit(range: range, newText: "replacement")]
        )
        let empty = DiagnosticCodeAction(title: "No edits", kind: "quickfix", edits: [])
        func diagnostic(_ code: String, _ actions: [DiagnosticCodeAction]) -> Diagnostic {
            Diagnostic(
                severity: .warning, code: code, message: code,
                primaryRange: range, secondaryRanges: [], codeActions: actions
            )
        }
        // The synthetic context has no tokens. Both source-backed edit routes
        // must produce no action, but valid explicit edits take precedence.
        let analysis = Analyzer.Analysis(
            uri: fixture.analysis.uri, path: fixture.analysis.path,
            result: FrontendResult(context: fixture.analysis.context, diagnostics: [
                diagnostic("Unknown", []),
                diagnostic("Unknown-empty", [empty]),
                diagnostic("KSWIFTK-SEMA-OVERRIDE", []),
                diagnostic("KSWIFTK-SEMA-0080", []),
                diagnostic("KSWIFTK-SEMA-OVERRIDE", [empty, explicit]),
            ]),
            fileID: fixture.analysis.fileID,
            sourceByteCount: fixture.analysis.sourceByteCount
        )
        let reported = try #require(DiagnosticsFeature.lspDiagnostics(for: analysis).first)
        func actions(_ request: LSPRange) -> [LSPCodeAction] {
            CodeActionFeature.codeActions(
                for: analysis,
                params: CodeActionParams(
                    textDocument: TextDocumentIdentifier(uri: analysis.uri), range: request,
                    context: CodeActionContext(diagnostics: [], only: ["quickfix"])
                )
            )
        }

        let point = LSPRange(start: reported.range.start, end: reported.range.start)
        let valid = actions(point)
        #expect(valid.map(\.title) == ["Keep explicit edit"])
        #expect(valid.first?.edit?.changes?[analysis.uri]?.first?.newText == "replacement")
        #expect(actions(LSPRange(
            start: LSPPosition(line: -1, character: 0), end: reported.range.end
        )).isEmpty)
        #expect(actions(LSPRange(
            start: reported.range.end, end: reported.range.start
        )).isEmpty)
    }

    private struct Fixture {
        let analysis: Analyzer.Analysis

        init() {
            let uri = "file:///tmp/LSPCodeActionSelection.kt"
            let path = Analyzer.path(forURI: uri)
            let sourceManager = SourceManager()
            let source = Data("// abcdef\n// ghijkl\n".utf8)
            let fileID = sourceManager.addFile(path: path, contents: source)
            let context = CompilationContext(
                options: CompilerOptions(
                    moduleName: "CodeActionFiltering",
                    inputs: [path],
                    outputPath: "/dev/null",
                    emit: .object,
                    target: .hostDefault()
                ),
                sourceManager: sourceManager,
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )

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
                path: path,
                result: FrontendResult(context: context, diagnostics: diagnostics),
                fileID: fileID,
                sourceByteCount: source.count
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
