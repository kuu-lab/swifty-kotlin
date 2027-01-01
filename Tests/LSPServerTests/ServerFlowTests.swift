#if canImport(Testing)
import Foundation
@testable import LSPServer
import Testing

@Suite("LSP.ServerFlow")
struct ServerFlowTests {
    @Test
    func documentStoreRejectsNewAndDropsOverBudgetReplacement() {
        let store = DocumentStore(maximumDocuments: 2, maximumTextBytes: 5)
        #expect(store.admit(uri: "a", version: 1, text: "é") == .accepted)
        #expect(store.admit(uri: "b", version: 1, text: "abc") == .accepted)
        #expect(store.documentCount == 2)
        #expect(store.totalTextBytes == 5)
        #expect(store.admit(uri: "c", version: 1, text: "") == .rejected(removedExisting: false))
        #expect(store.document(for: "a")?.text == "é")
        #expect(store.admit(uri: "a", version: 2, text: "éé") == .rejected(removedExisting: true))
        #expect(store.document(for: "a") == nil)
        #expect(store.totalTextBytes == 3)
        #expect(store.admit(uri: "c", version: 2, text: "é") == .accepted)
        #expect(store.totalTextBytes == 5)
        store.close(uri: "b")
        store.update(uri: "a", version: 3, text: "abc")
        #expect(store.version(for: "a") == 3)
        #expect(store.documentCount == 2)
        #expect(store.totalTextBytes == 5)
        store.close(uri: "a")
        store.close(uri: "c")
        #expect(store.totalTextBytes == 0)

        let byteLimited = DocumentStore(maximumDocuments: 8, maximumTextBytes: 2)
        byteLimited.open(uri: "a", version: 1, text: "é")
        #expect(byteLimited.admit(uri: "b", version: 1, text: "x") == .rejected(removedExisting: false))
        #expect(byteLimited.documentCount == 1)
        #expect(byteLimited.totalTextBytes == 2)
    }

    @Test
    func rejectedDocumentDoesNotAnalyzeAndCanReadmitFullText() throws {
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let store = DocumentStore(maximumDocuments: 1, maximumTextBytes: 64)
            let scheduler = ManualLSPDebounceScheduler()
            let events = LSPAnalysisEventRecorder()
            let analyzer = Analyzer(stdlibLibraryPath: artifactPath, analysisEvent: { events.record($0) })
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: analyzer, scheduler: scheduler, store: store
            )
            let a = "file:///a.kt", b = "file:///b.kt"
            let first = "fun a() {}"
            let pending = "fun pending() {}"
            let second = "fun b() {}"
            func open(_ uri: String, _ text: String) {
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didOpen",
                    params: JSONCoding.toObject(DidOpenTextDocumentParams(
                        textDocument: TextDocumentItem(uri: uri, languageId: "kotlin", version: 1, text: text)
                    ))!
                ))
            }
            func change(_ uri: String, _ version: Int, _ text: String) {
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didChange",
                    params: JSONCoding.toObject(DidChangeTextDocumentParams(
                        textDocument: VersionedTextDocumentIdentifier(uri: uri, version: version),
                        contentChanges: [TextDocumentContentChangeEvent(text: text)]
                    ))!
                ))
            }
            func save(_ uri: String, _ text: String) {
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didSave",
                    params: JSONCoding.toObject(DidSaveTextDocumentParams(
                        textDocument: TextDocumentIdentifier(uri: uri), text: text
                    ))!
                ))
            }
            open(a, first)
            open(b, second)
            change(b, 2, second)
            save(b, second)
            #expect(events.startedTexts == [first])
            #expect(store.document(for: b) == nil)
            #expect(analyzer.analysis(for: b) == nil)
            #expect(store.documentCount == 1)

            // A replacement that exceeds the budget invalidates the pending
            // generation and clears only the former admitted document.
            change(a, 2, pending)
            weak var pendingSnapshot = store.snapshot(for: a)
            #expect(pendingSnapshot != nil)
            change(a, 3, String(repeating: "é", count: 33))
            #expect(pendingSnapshot == nil)
            scheduler.runAll()
            #expect(events.startedTexts == [first])
            #expect(store.documentCount == 0)
            #expect(store.totalTextBytes == 0)
            #expect(analyzer.analysis(for: a) == nil)
            let rejectedPublishes = LSPTestSupport.decodeMessages(from: output).filter {
                ($0["method"] as? String) == "textDocument/publishDiagnostics"
            }
            #expect(rejectedPublishes.count == 2)
            if let params = rejectedPublishes.last?["params"] as? [String: Any] {
                #expect((params["uri"] as? String) == a)
                #expect((params["diagnostics"] as? [Any])?.isEmpty == true)
            } else {
                Issue.record("Expected diagnostics clear for the former admitted document")
            }

            // A later full-text notification can be admitted. A cache miss
            // (including LRU eviction) reanalyzes the current stored snapshot.
            save(b, second)
            #expect(store.text(for: b) == second)
            #expect(store.documentCount == 1)
            #expect(events.startedTexts == [first, second])
            analyzer.remove(uri: b)
            _ = server.handle(LSPTestSupport.message(
                id: 1, method: "textDocument/documentSymbol",
                params: JSONCoding.toObject(DocumentSymbolParams(
                    textDocument: TextDocumentIdentifier(uri: b)
                ))!
            ))
            #expect(events.startedTexts == [first, second, second])
            #expect(analyzer.analysis(for: b) != nil)
        }
    }

    @Test
    func initializeShutdownAndDiagnosticsLifecycle() throws {
        let uri = "file:///tmp/LSPServerFlow.kt"
        let source = "fun main() {\n    val x: Int = 1\n}\n"

        let openParams = DidOpenTextDocumentParams(
            textDocument: TextDocumentItem(uri: uri, languageId: "kotlin", version: 1, text: source)
        )

        let messages: [[String: Any]] = [
            LSPTestSupport.message(id: 1, method: "initialize", params: [String: Any]()),
            LSPTestSupport.message(method: "initialized", params: [String: Any]()),
            LSPTestSupport.message(method: "textDocument/didOpen", params: JSONCoding.toObject(openParams)!),
            LSPTestSupport.message(id: 2, method: "shutdown"),
            LSPTestSupport.message(method: "exit"),
        ]

        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let output = MemoryOutputStream()
            let connection = JSONRPCConnection(input: MemoryInputStream(LSPTestSupport.frame(messages)), output: output)
            let server = Server(
                connection: connection,
                analyzer: Analyzer(stdlibLibraryPath: artifactPath)
            )

            let exitCode = server.run()
            #expect(exitCode == 0, "shutdown followed by exit should yield exit code 0")

            let sent = LSPTestSupport.decodeMessages(from: output)

            let initializeResponse = sent.first { ($0["id"] as? Int) == 1 }
            #expect(initializeResponse != nil, "Expected an initialize response")
            if let result = initializeResponse?["result"] as? [String: Any],
               let capabilities = result["capabilities"] as? [String: Any]
            {
                #expect((capabilities["hoverProvider"] as? Bool) == true)
                #expect((capabilities["definitionProvider"] as? Bool) == true)
                #expect((capabilities["documentSymbolProvider"] as? Bool) == true)
                #expect((capabilities["codeActionProvider"] as? Bool) == true)
            } else {
                Issue.record("initialize result should contain capabilities")
            }

            let publish = sent.first { ($0["method"] as? String) == "textDocument/publishDiagnostics" }
            #expect(publish != nil, "Expected a publishDiagnostics notification")
            if let params = publish?["params"] as? [String: Any] {
                #expect((params["uri"] as? String) == uri)
                #expect(params["diagnostics"] != nil)
            }

            #expect(sent.contains { ($0["id"] as? Int) == 2 }, "Expected a shutdown response")
        }
    }

    @Test
    func didChangeDebouncePublishesOnlyTheLatestVersion() throws {
        let uri = "file:///tmp/LSPDebounce.kt"
        let initialSource = "fun main() {}\n"
        let intermediateSource = "fun broken( {\n    val =\n}\n"
        let finalSource = "fun main() {\n    val answer: Int = 42\n}\n"
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let scheduler = ManualLSPDebounceScheduler()
            let eventRecorder = LSPAnalysisEventRecorder()
            let analyzer = Analyzer(stdlibLibraryPath: artifactPath, analysisEvent: { event in
                eventRecorder.record(event)
            })
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: analyzer,
                scheduler: scheduler,
                debounceInterval: .milliseconds(150)
            )

            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didOpen",
                params: JSONCoding.toObject(DidOpenTextDocumentParams(
                    textDocument: TextDocumentItem(
                        uri: uri,
                        languageId: "kotlin",
                        version: 1,
                        text: initialSource
                    )
                ))!
            ))
            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didChange",
                params: JSONCoding.toObject(DidChangeTextDocumentParams(
                    textDocument: VersionedTextDocumentIdentifier(uri: uri, version: 2),
                    contentChanges: [TextDocumentContentChangeEvent(text: intermediateSource)]
                ))!
            ))
            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didChange",
                params: JSONCoding.toObject(DidChangeTextDocumentParams(
                    textDocument: VersionedTextDocumentIdentifier(uri: uri, version: 3),
                    contentChanges: [TextDocumentContentChangeEvent(text: finalSource)]
                ))!
            ))

            let beforeDebounce = LSPTestSupport.decodeMessages(from: output)
            let beforePublish = beforeDebounce.filter {
                ($0["method"] as? String) == "textDocument/publishDiagnostics"
            }
            #expect(beforePublish.count == 1, "didChange must not publish before the debounce fires")

            scheduler.runAll()

            let sent = LSPTestSupport.decodeMessages(from: output)
            let publishes = sent.filter {
                ($0["method"] as? String) == "textDocument/publishDiagnostics"
            }
            #expect(publishes.count == 2, "Only didOpen and the final didChange should publish")
            let changedPublishes = publishes.dropFirst()
            #expect(changedPublishes.allSatisfy {
                guard let params = $0["params"] as? [String: Any] else { return false }
                return (params["version"] as? Int) == 3
            }, "An intermediate didChange version must never be published")
            if let params = changedPublishes.first?["params"] as? [String: Any] {
                #expect((params["diagnostics"] as? [Any])?.isEmpty == true)
            } else {
                Issue.record("Expected diagnostics for the final didChange")
            }
            #expect(eventRecorder.startedTexts == [initialSource, finalSource])
            #expect(!eventRecorder.startedTexts.contains(intermediateSource))
        }
    }

    @Test
    func staleAnalysisCannotCacheOrPublishAfterGenerationAdvances() throws {
        let uri = "file:///tmp/LSPGeneration.kt"
        let staleSource = "fun broken( {\n    val =\n}\n"
        let latestSource = "fun main() {\n    val answer: Int = 42\n}\n"
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let scheduler = ManualLSPDebounceScheduler()
            let analysisEvent = BlockingLSPAnalysisEvent()
            let analyzer = Analyzer(stdlibLibraryPath: artifactPath, analysisEvent: { event in
                analysisEvent.observe(event)
            })
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: analyzer,
                scheduler: scheduler
            )

            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didChange",
                params: JSONCoding.toObject(DidChangeTextDocumentParams(
                    textDocument: VersionedTextDocumentIdentifier(uri: uri, version: 2),
                    contentChanges: [TextDocumentContentChangeEvent(text: staleSource)]
                ))!
            ))
            let oldAnalysis = scheduler.runNextAsync()
            analysisEvent.waitUntilStarted()

            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didChange",
                params: JSONCoding.toObject(DidChangeTextDocumentParams(
                    textDocument: VersionedTextDocumentIdentifier(uri: uri, version: 3),
                    contentChanges: [TextDocumentContentChangeEvent(text: latestSource)]
                ))!
            ))
            #expect(analyzer.analysis(for: uri) == nil)

            analysisEvent.release()
            oldAnalysis.wait()
            analysisEvent.waitUntilCompleted()

            let staleMessages = LSPTestSupport.decodeMessages(from: output).filter {
                ($0["method"] as? String) == "textDocument/publishDiagnostics"
            }
            #expect(staleMessages.isEmpty)
            #expect(analyzer.analysis(for: uri) == nil)

            scheduler.runAll()

            let publishes = LSPTestSupport.decodeMessages(from: output).filter {
                ($0["method"] as? String) == "textDocument/publishDiagnostics"
            }
            #expect(publishes.count == 1)
            if let params = publishes.first?["params"] as? [String: Any] {
                #expect((params["version"] as? Int) == 3)
                #expect((params["diagnostics"] as? [Any])?.isEmpty == true)
            } else {
                Issue.record("Expected the latest diagnostics publication")
            }
            #expect(analysisEvent.analyzedTexts == [staleSource, latestSource])
            #expect(analyzer.analysis(for: uri) != nil)
        }
    }

    @Test
    func didCloseInvalidatesPendingChangeAndStalePublish() throws {
        let uri = "file:///tmp/LSPDebounceClose.kt"
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let scheduler = ManualLSPDebounceScheduler()
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: Analyzer(stdlibLibraryPath: artifactPath),
                scheduler: scheduler
            )

            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didOpen",
                params: JSONCoding.toObject(DidOpenTextDocumentParams(
                    textDocument: TextDocumentItem(
                        uri: uri,
                        languageId: "kotlin",
                        version: 1,
                        text: "fun main() {}\n"
                    )
                ))!
            ))
            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didChange",
                params: JSONCoding.toObject(DidChangeTextDocumentParams(
                    textDocument: VersionedTextDocumentIdentifier(uri: uri, version: 2),
                    contentChanges: [TextDocumentContentChangeEvent(text: "fun broken( {\n    val =\n}\n")]
                ))!
            ))
            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didClose",
                params: JSONCoding.toObject(DidCloseTextDocumentParams(
                    textDocument: TextDocumentIdentifier(uri: uri)
                ))!
            ))

            scheduler.runAll()

            let publishes = LSPTestSupport.decodeMessages(from: output).filter {
                ($0["method"] as? String) == "textDocument/publishDiagnostics"
            }
            #expect(publishes.count == 2, "didClose should only add the diagnostics clear")
            if let last = publishes.last,
               let params = last["params"] as? [String: Any]
            {
                #expect((params["uri"] as? String) == uri)
                #expect((params["diagnostics"] as? [Any])?.isEmpty == true)
                #expect(params["version"] == nil || params["version"] is NSNull)
            } else {
                Issue.record("Expected a diagnostics clear notification on didClose")
            }
        }
    }
}

extension ServerFlowTests {
    @Test
    func framedUnknownMethodsDistinguishMissingAndExplicitNullIDs() throws {
        let unicodeMethod = "unknown/メソッド\u{0000}suffix"
        let messages: [[String: Any]] = [
            ["jsonrpc": "2.0", "id": 1, "result": NSNull()],
            ["jsonrpc": "2.0", "id": 2, "method": 12],
            ["jsonrpc": "2.0", "id": 3, "method": "initialized"],
            ["jsonrpc": "2.0", "method": unicodeMethod],
            ["jsonrpc": "2.0", "id": NSNull(), "method": unicodeMethod],
            ["jsonrpc": "2.0", "id": "request", "method": "exit\u{0000}"],
            ["jsonrpc": "2.0", "id": 4, "method": ""],
        ]
        let result = runFrames(messages)

        #expect(result.exitCode == 1)
        try #require(result.replies.count == 3)
        #expect(result.replies[0]["id"] is NSNull)
        #expect(result.replies[1]["id"] as? String == "request")
        #expect(result.replies[2]["id"] as? Int == 4)
        for (reply, method) in zip(result.replies, [unicodeMethod, "exit\u{0000}", ""]) {
            #expect(reply["jsonrpc"] as? String == "2.0")
            #expect(reply["result"] == nil)
            let error = try #require(reply["error"] as? [String: Any])
            #expect(error["code"] as? Int == -32601)
            #expect(error["message"] as? String == "Method not found: \(method)")
        }
    }

    @Test
    func documentURILimitCountsUTF8AndLeavesOtherParametersAlone() {
        func params(_ uri: String) -> [String: Any] { ["textDocument": ["uri": uri]] }
        #expect(!Server.hasOversizedDocumentURI(params("é"), limit: 2))
        #expect(Server.hasOversizedDocumentURI(params("é"), limit: 1))
        #expect(!Server.hasOversizedDocumentURI(params("😀"), limit: 4))
        #expect(Server.hasOversizedDocumentURI(params("😀"), limit: 3))
        #expect(!Server.hasOversizedDocumentURI(params("file:///a.kt")))
        #expect(!Server.hasOversizedDocumentURI(params("custom://document/é")))
        let exact = String(repeating: "a", count: Server.maximumDocumentURIBytes)
        #expect(!Server.hasOversizedDocumentURI(params(exact)))
        #expect(Server.hasOversizedDocumentURI(params(exact + "a")))
        #expect(!Server.hasOversizedDocumentURI(["uri": "ignored"], limit: 0))
        #expect(!Server.hasOversizedDocumentURI(["textDocument": ["uri": 42]], limit: 0))
    }

    @Test
    func oversizedDocumentURIsNeverAnalyzeOrEchoAndNormalRequestsStillWork() throws {
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let scheduler = ManualLSPDebounceScheduler()
            let events = LSPAnalysisEventRecorder()
            let analyzer = Analyzer(stdlibLibraryPath: artifactPath, analysisEvent: { events.record($0) })
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: analyzer, scheduler: scheduler
            )
            let bad = "file:///" + String(repeating: "é", count: Server.maximumDocumentURIBytes / 2)
            let source = "fun main() {}"
            let params: [String: Any] = [
                "textDocument": ["uri": bad, "version": 1, "languageId": "kotlin", "text": source] as [String: Any],
                "contentChanges": [["text": source]],
                "text": source,
                "position": ["line": 0, "character": 0],
                "range": ["start": ["line": 0, "character": 0], "end": ["line": 0, "character": 0]],
                "context": ["diagnostics": []],
            ]
            for method in ["didOpen", "didChange", "didSave", "didClose"] {
                _ = server.handle(LSPTestSupport.message(method: "textDocument/" + method, params: params))
            }
            scheduler.runAll()
            #expect(events.startedTexts.isEmpty)
            #expect(analyzer.analysis(for: bad) == nil)
            #expect(LSPTestSupport.decodeMessages(from: output).isEmpty)

            for (index, method) in ["hover", "definition", "documentSymbol", "codeAction"].enumerated() {
                _ = server.handle(LSPTestSupport.message(id: index + 1, method: "textDocument/" + method, params: params))
            }
            // Unknown and non-document dispatch semantics are not replaced
            // by the URI policy, even with an otherwise oversized URI field.
            _ = server.handle(LSPTestSupport.message(id: 5, method: "textDocument/unknown", params: params))
            _ = server.handle(LSPTestSupport.message(id: 6, method: "initialize", params: params))
            let replies = LSPTestSupport.decodeMessages(from: output)
            #expect(replies.count == 6)
            #expect(!String(describing: replies).contains(bad))
            for index in 1 ... 4 {
                let reply = try #require(replies.first { ($0["id"] as? Int) == index })
                let error = try #require(reply["error"] as? [String: Any])
                #expect(error["code"] as? Int == -32602)
                #expect(error["message"] as? String == "Document URI exceeds the byte limit")
            }
            let unknown = try #require(replies.first { ($0["id"] as? Int) == 5 })
            #expect((unknown["error"] as? [String: Any])?["code"] as? Int == -32601)
            #expect(replies.first { ($0["id"] as? Int) == 6 }?["result"] != nil)
            #expect(events.startedTexts.isEmpty)

            let normal = "file:///accepted.kt"
            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didOpen",
                params: JSONCoding.toObject(DidOpenTextDocumentParams(
                    textDocument: TextDocumentItem(uri: normal, languageId: "kotlin", version: 1, text: source)
                ))!
            ))
            #expect(events.startedTexts == [source])
            #expect(analyzer.analysis(for: normal) != nil)
            let final = LSPTestSupport.decodeMessages(from: output)
            let publish = try #require(final.last { ($0["method"] as? String) == "textDocument/publishDiagnostics" })
            #expect((publish["params"] as? [String: Any])?["uri"] as? String == normal)
        }
    }

    @Test
    func framedShutdownRepliesPrecedeExitAndKeepDispatchActive() throws {
        let messages: [[String: Any]] = [
            LSPTestSupport.message(method: "shutdown"),
            ["jsonrpc": "2.0", "id": NSNull(), "method": "shutdown"],
            LSPTestSupport.message(id: 7, method: "shutdown"),
            LSPTestSupport.message(id: 8, method: "textDocument/hover"),
            LSPTestSupport.message(id: 9, method: "unknown"),
            LSPTestSupport.message(id: 10, method: "exit"),
            LSPTestSupport.message(id: 11, method: "initialize"),
        ]
        let result = runFrames(messages)

        #expect(result.exitCode == 0)
        try #require(result.replies.count == 4)
        #expect(result.replies[0]["id"] is NSNull)
        #expect(result.replies.dropFirst().compactMap { $0["id"] as? Int } == [7, 8, 9])
        #expect(result.replies.prefix(3).allSatisfy { $0["result"] is NSNull && $0["error"] == nil })
        #expect((result.replies[3]["error"] as? [String: Any])?["code"] as? Int == -32601)
    }

    @Test
    func framedExitAndEOFRespectShutdownOrdering() {
        let exit = LSPTestSupport.message(method: "exit")
        let shutdown = LSPTestSupport.message(id: 1, method: "shutdown")
        let earlyExit = runFrames([exit, shutdown])
        #expect(earlyExit.exitCode == 1)
        #expect(earlyExit.replies.isEmpty)

        let notification = LSPTestSupport.message(method: "shutdown")
        let notificationExit = runFrames([notification, exit])
        #expect(notificationExit.exitCode == 0)
        #expect(notificationExit.replies.isEmpty)

        #expect(runFrames([]).exitCode == 1)
        let shutdownEOF = runFrames([shutdown])
        #expect(shutdownEOF.exitCode == 0)
        #expect(shutdownEOF.replies.count == 1)
        #expect(shutdownEOF.replies.first?["result"] is NSNull)
    }

    private func runFrames(_ messages: [[String: Any]]) -> (exitCode: Int32, replies: [[String: Any]]) {
        let output = MemoryOutputStream()
        let input = MemoryInputStream(LSPTestSupport.frame(messages))
        let server = Server(connection: JSONRPCConnection(input: input, output: output))
        let exitCode = server.run()
        return (exitCode, LSPTestSupport.decodeMessages(from: output))
    }
}

extension ServerFlowTests {
    @Test
    func publishesUTF16DiagnosticRangeAfterCRLFAndBlankLine() throws {
        let uri = "file:///tmp/SourcePositions.kt"
        let source = "// header\r\n\r\n/* 😀 */ ~\r\n"
        let open = DidOpenTextDocumentParams(
            textDocument: TextDocumentItem(uri: uri, languageId: "kotlin", version: 1, text: source)
        )
        let artifactPath = try LSPTestSupport.makeEmptyStdlibArtifact()
        defer { try? FileManager.default.removeItem(atPath: artifactPath) }
        let output = MemoryOutputStream()
        let server = Server(
            connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
            analyzer: Analyzer(stdlibLibraryPath: artifactPath)
        )
        _ = server.handle(LSPTestSupport.message(
            method: "textDocument/didOpen", params: JSONCoding.toObject(open)!
        ))

        let sent = LSPTestSupport.decodeMessages(from: output)
        let publish = try #require(sent.first { ($0["method"] as? String) == "textDocument/publishDiagnostics" })
        let payload = try #require(publish["params"])
        let params = try #require(JSONCoding.decode(PublishDiagnosticsParams.self, from: payload))
        let diagnostic = try #require(params.diagnostics.first { $0.code == "KSWIFTK-LEX-0001" })
        #expect(diagnostic.range.start == LSPPosition(line: 2, character: 9))
        #expect(diagnostic.range.end == LSPPosition(line: 2, character: 10))
    }
}
extension ServerFlowTests {
    @Test
    func closedDocumentsReleaseTheirSnapshots() throws {
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let store = DocumentStore()
            let scheduler = ManualLSPDebounceScheduler()
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: Analyzer(stdlibLibraryPath: artifactPath),
                scheduler: scheduler, store: store
            )
            for index in 0 ..< 1_000 {
                let uri = "file:///tmp/LSPClosedGeneration\(index).kt"
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didOpen",
                    params: JSONCoding.toObject(DidOpenTextDocumentParams(
                        textDocument: TextDocumentItem(uri: uri, languageId: "kotlin", version: 1, text: "")
                    ))!
                ))
                weak var snapshot = store.snapshot(for: uri)
                #expect(snapshot != nil)
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didClose",
                    params: JSONCoding.toObject(DidCloseTextDocumentParams(
                        textDocument: TextDocumentIdentifier(uri: uri)
                    ))!
                ))
                #expect(snapshot == nil)
                #expect(store.documentCount == 0)
            }
        }
    }

    @Test(arguments: [nil, 1, 2] as [Int?])
    func closedGenerationCannotPublishAfterAnalysisFinishes(reopenedVersion: Int?) throws {
        let uri = "file:///tmp/LSPInFlightClose.kt"
        let oldText = "fun broken( {"
        let newText = "fun main() {}"
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let store = DocumentStore()
            let scheduler = ManualLSPDebounceScheduler()
            let started = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            let analyzer = Analyzer(stdlibLibraryPath: artifactPath, analysisEvent: { event in
                if case let .started(_, text) = event, text == oldText {
                    started.signal()
                    release.wait()
                }
            })
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: analyzer,
                scheduler: scheduler, store: store
            )
            func change(version: Int, text: String) {
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didChange",
                    params: JSONCoding.toObject(DidChangeTextDocumentParams(
                        textDocument: VersionedTextDocumentIdentifier(uri: uri, version: version),
                        contentChanges: [TextDocumentContentChangeEvent(text: text)]
                    ))!
                ))
            }
            change(version: 1, text: oldText)
            let inFlight = scheduler.runNextAsync()
            defer {
                release.signal()
                inFlight.wait()
            }
            let didStart = started.wait(timeout: .now() + .seconds(5))
            try #require(didStart == .success)
            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didClose",
                params: JSONCoding.toObject(DidCloseTextDocumentParams(
                    textDocument: TextDocumentIdentifier(uri: uri)
                ))!
            ))
            #expect(store.documentCount == 0)
            if let reopenedVersion {
                // didChange without a preceding didOpen is supported by DocumentStore.
                // Reusing a numeric generation here would allow the old job to commit.
                change(version: reopenedVersion, text: newText)
                #expect(store.documentCount == 1)
            }
            release.signal()
            inFlight.wait()
            #expect(analyzer.analysis(for: uri) == nil)
            let messages = LSPTestSupport.decodeMessages(from: output)
            try #require(messages.count == 1)
            let clear = try #require(messages[0]["params"] as? [String: Any])
            #expect(clear["uri"] as? String == uri)
            #expect((clear["diagnostics"] as? [Any])?.isEmpty == true)
            #expect(clear["version"] == nil || clear["version"] is NSNull)

            scheduler.runAll()
            let after = LSPTestSupport.decodeMessages(from: output)
            #expect(after.count == (reopenedVersion != nil ? 2 : 1))
            if let reopenedVersion {
                let latest = try #require(after.last?["params"] as? [String: Any])
                #expect(latest["version"] as? Int == reopenedVersion)
                #expect(analyzer.analysis(for: uri) != nil)
            }
        }
    }
}

#endif
