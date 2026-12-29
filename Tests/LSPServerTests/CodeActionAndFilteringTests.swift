#if canImport(Testing)
import CompilerCore
import Foundation
@testable import LSPServer
import Testing

@Suite("LSP.CodeAction")
struct CodeActionTests {
    @Test
    func overrideActionAppliesAndReanalysisClearsDiagnostic() throws {
        let uri = "file:///tmp/LSPCodeActionOverride.kt"
        let source = """
        interface Greeter {
            fun greet(): String
        }
        class Impl : Greeter {
            /* 😀 */ fun greet(): String = "ok"
        }
        """
        let (server, analyzer, output, scheduler) = makeServer(uri: uri, source: source)
        _ = scheduler

        let diagnostic = try #require(
            currentDiagnostic(code: "KSWIFTK-SEMA-OVERRIDE", analyzer: analyzer, uri: uri)
        )
        let actions = try requestActions(
            server: server,
            output: output,
            id: 2,
            uri: uri,
            range: diagnostic.range,
            context: CodeActionContext(diagnostics: [diagnostic], only: ["quickfix"])
        )
        let action = try #require(actions.first)
        #expect(action.title == "Add 'override' keyword")
        #expect(action.kind == "quickfix")
        let edits = try #require(action.edit?.changes?[uri])
        let edit = try #require(edits.first)
        #expect(edit.range.start == edit.range.end)
        #expect(edit.newText == "override ")

        let applied = try apply(edits, to: source, uri: uri)
        #expect(applied.contains("/* 😀 */ override fun greet"))

        let updated = Analyzer().analyze(uri: uri, text: applied)
        #expect(
            !updated.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OVERRIDE" },
            "Applying the override edit should remove the original diagnostic: \(updated.diagnostics)"
        )
    }

    @Test
    func constVarActionUsesUTF16RangeAndReanalysisClearsDiagnostic() throws {
        let uri = "file:///tmp/LSPCodeActionConst.kt"
        let source = "/* 😀 */ const var answer: Int = 1\n"
        let (server, analyzer, output, scheduler) = makeServer(uri: uri, source: source)
        _ = scheduler

        let diagnostic = try #require(
            currentDiagnostic(code: "KSWIFTK-SEMA-0080", analyzer: analyzer, uri: uri)
        )
        let actions = try requestActions(
            server: server,
            output: output,
            id: 2,
            uri: uri,
            range: diagnostic.range,
            context: CodeActionContext(diagnostics: [diagnostic], only: ["quickfix"])
        )
        let action = try #require(actions.first)
        #expect(action.title == "Remove 'const' modifier")
        let edits = try #require(action.edit?.changes?[uri])
        let edit = try #require(edits.first)
        #expect(edit.newText.isEmpty)
        #expect(edit.range.start.line == 0)
        #expect(edit.range.start.character == 9, "The emoji must count as two UTF-16 code units")
        #expect(edit.range.end.character == 15)

        let applied = try apply(edits, to: source, uri: uri)
        #expect(applied == "/* 😀 */ var answer: Int = 1\n")

        let updated = Analyzer().analyze(uri: uri, text: applied)
        #expect(
            !updated.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0080" },
            "Applying the const edit should remove the original diagnostic: \(updated.diagnostics)"
        )
    }

    @Test
    func codeActionHonorsRangeContextOnlyAndCurrentDocument() throws {
        let uri = "file:///tmp/LSPCodeActionFiltering.kt"
        let source = "const var answer: Int = 1\n"
        let fixedSource = "var answer: Int = 1\n"
        let (server, analyzer, output, scheduler) = makeServer(uri: uri, source: source)
        let diagnostic = try #require(
            currentDiagnostic(code: "KSWIFTK-SEMA-0080", analyzer: analyzer, uri: uri)
        )

        let wrongKind = try requestActions(
            server: server,
            output: output,
            id: 2,
            uri: uri,
            range: diagnostic.range,
            context: CodeActionContext(diagnostics: [diagnostic], only: ["source.organizeImports"])
        )
        #expect(wrongKind.isEmpty)

        let invalidRange = LSPRange(
            start: LSPPosition(line: -1, character: 0),
            end: diagnostic.range.end
        )
        let invalid = try requestActions(
            server: server,
            output: output,
            id: 3,
            uri: uri,
            range: invalidRange,
            context: CodeActionContext(diagnostics: [diagnostic], only: ["quickfix"])
        )
        #expect(invalid.isEmpty)

        _ = server.handle(LSPTestSupport.message(
            method: "textDocument/didChange",
            params: JSONCoding.toObject(DidChangeTextDocumentParams(
                textDocument: VersionedTextDocumentIdentifier(uri: uri, version: 2),
                contentChanges: [TextDocumentContentChangeEvent(text: fixedSource)]
            ))!
        ))
        scheduler.runAll()

        let stale = try requestActions(
            server: server,
            output: output,
            id: 4,
            uri: uri,
            range: diagnostic.range,
            context: CodeActionContext(diagnostics: [diagnostic], only: ["quickfix"])
        )
        #expect(stale.isEmpty, "A code action request carrying an old diagnostic must not edit the new document")
        #expect(analyzer.analysis(for: uri)?.diagnostics.allSatisfy { $0.code != "KSWIFTK-SEMA-0080" } == true)

        let unknown = try requestActions(
            server: server,
            output: output,
            id: 5,
            uri: "file:///tmp/LSPCodeActionUnknown.kt",
            range: diagnostic.range,
            context: CodeActionContext(diagnostics: [diagnostic], only: ["quickfix"])
        )
        #expect(unknown.isEmpty)
    }

    @Test
    func sourceBackedTokenPackingPreservesConstGapsAndOverrideSelection() throws {
        let uri = "file:///tmp/LSPPackedEdits.kt"
        let path = Analyzer.path(forURI: uri)
        func actions(
            source: String, tokens tokenSpecs: [(TokenKind, Range<Int>)],
            code: String, diagnosticOffsets: Range<Int>
        ) -> [LSPCodeAction] {
            let sourceManager = SourceManager()
            let fileID = sourceManager.addFile(path: path, contents: Data(source.utf8))
            func range(_ offsets: Range<Int>) -> SourceRange {
                SourceRange(
                    start: SourceLocation(file: fileID, offset: offsets.lowerBound),
                    end: SourceLocation(file: fileID, offset: offsets.upperBound)
                )
            }
            let context = CompilationContext(
                options: CompilerOptions(
                    moduleName: "PackedEdits", inputs: [path], outputPath: "/dev/null",
                    emit: .object, target: .hostDefault(), includeStdlib: false
                ),
                sourceManager: sourceManager, diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            let tokens = tokenSpecs.map { kind, offsets in
                Token(kind: kind, range: range(offsets), leadingTrivia: [], trailingTrivia: [])
            }
            context.storeLexResults(allTokens: tokens, tokensByFile: [(fileID, tokens)])
            let diagnostic = Diagnostic(
                severity: .error, code: code, message: code,
                primaryRange: range(diagnosticOffsets), secondaryRanges: [], codeActions: []
            )
            let analysis = Analyzer.Analysis(
                uri: uri, path: path,
                result: FrontendResult(context: context, diagnostics: [diagnostic]), fileID: fileID,
                sourceByteCount: source.utf8.count
            )
            let reported = DiagnosticsFeature.lspDiagnostics(for: analysis)[0]
            return CodeActionFeature.codeActions(
                for: analysis,
                params: CodeActionParams(
                    textDocument: TextDocumentIdentifier(uri: uri), range: reported.range,
                    context: CodeActionContext(diagnostics: [reported], only: ["quickfix"])
                )
            )
        }

        for gap in ["", " ", "\t  ", "\n", "/* gap */", "\u{00A0}"] {
            let start = 5 + gap.utf8.count
            let source = "const\(gap)var x\n"
            let result = actions(
                source: source, tokens: [(.keyword(.const), 0 ..< 5), (.keyword(.var), start ..< (start + 3))],
                code: "KSWIFTK-SEMA-0080", diagnosticOffsets: 0 ..< source.utf8.count
            )
            let edit = try #require(result.first?.edit?.changes?[uri]?.first)
            #expect(result.count == 1)
            #expect(edit.newText.isEmpty)
            #expect(edit.range.start == LSPPosition(line: 0, character: 0))
            let horizontal = gap.unicodeScalars.allSatisfy { $0 == " " || $0 == "\t" }
            #expect(edit.range.end == LSPPosition(line: 0, character: horizontal ? 5 + gap.utf16.count : 5))
        }

        // An unmatched in-range const is not skipped in search of another.
        #expect(actions(
            source: "const fun const var",
            tokens: [(.keyword(.const), 0 ..< 5), (.keyword(.fun), 6 ..< 9),
                     (.keyword(.const), 10 ..< 15), (.keyword(.var), 16 ..< 19)],
            code: "KSWIFTK-SEMA-0080", diagnosticOffsets: 0 ..< 19
        ).isEmpty)
        #expect(actions(
            source: "const", tokens: [(.keyword(.const), 0 ..< 5)],
            code: "KSWIFTK-SEMA-0080", diagnosticOffsets: 0 ..< 5
        ).isEmpty)

        let override = actions(
            source: "val /* 😀 */ fun var",
            tokens: [(.keyword(.val), 0 ..< 3), (.keyword(.fun), 15 ..< 18), (.keyword(.var), 19 ..< 22)],
            code: "KSWIFTK-SEMA-OVERRIDE", diagnosticOffsets: 15 ..< 22
        )
        let insertion = try #require(override.first?.edit?.changes?[uri]?.first)
        #expect(override.count == 1)
        #expect(insertion.newText == "override ")
        #expect(insertion.range.start == LSPPosition(line: 0, character: 13))
        #expect(insertion.range.start == insertion.range.end)
    }

    private func makeServer(
        uri: String,
        source: String
    ) -> (
        server: Server,
        analyzer: Analyzer,
        output: MemoryOutputStream,
        scheduler: ManualLSPDebounceScheduler
    ) {
        let analyzer = Analyzer()
        let scheduler = ManualLSPDebounceScheduler()
        let output = MemoryOutputStream()
        let server = Server(
            connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
            analyzer: analyzer,
            scheduler: scheduler
        )
        _ = server.handle(LSPTestSupport.message(
            method: "textDocument/didOpen",
            params: JSONCoding.toObject(DidOpenTextDocumentParams(
                textDocument: TextDocumentItem(uri: uri, languageId: "kotlin", version: 1, text: source)
            ))!
        ))
        return (server, analyzer, output, scheduler)
    }

    private func currentDiagnostic(
        code: String,
        analyzer: Analyzer,
        uri: String
    ) -> LSPDiagnostic? {
        guard let analysis = analyzer.analysis(for: uri) else { return nil }
        return DiagnosticsFeature.lspDiagnostics(for: analysis).first { $0.code == code }
    }

    private func requestActions(
        server: Server,
        output: MemoryOutputStream,
        id: Int,
        uri: String,
        range: LSPRange,
        context: CodeActionContext
    ) throws -> [LSPCodeAction] {
        _ = server.handle(LSPTestSupport.message(
            id: id,
            method: "textDocument/codeAction",
            params: JSONCoding.toObject(CodeActionParams(
                textDocument: TextDocumentIdentifier(uri: uri),
                range: range,
                context: context
            ))!
        ))
        let response = try #require(
            LSPTestSupport.decodeMessages(from: output).last { ($0["id"] as? Int) == id }
        )
        let result = try #require(response["result"])
        return JSONCoding.decode([LSPCodeAction].self, from: result) ?? []
    }

    private func apply(_ edits: [LSPTextEdit], to source: String, uri: String) throws -> String {
        let sourceManager = SourceManager()
        let fileID = sourceManager.addFile(path: Analyzer.path(forURI: uri), contents: Data(source.utf8))
        var data = Data(source.utf8)
        let byteEdits = try edits.map { edit -> (start: Int, end: Int, text: Data) in
            let start = try #require(sourceManager.offset(
                ofLine: edit.range.start.line,
                utf16Character: edit.range.start.character,
                in: fileID
            ))
            let end = try #require(sourceManager.offset(
                ofLine: edit.range.end.line,
                utf16Character: edit.range.end.character,
                in: fileID
            ))
            return (start, end, Data(edit.newText.utf8))
        }.sorted { $0.start > $1.start }
        for edit in byteEdits {
            data.replaceSubrange(edit.start ..< edit.end, with: edit.text)
        }
        return String(decoding: data, as: UTF8.self)
    }
}
#endif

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
