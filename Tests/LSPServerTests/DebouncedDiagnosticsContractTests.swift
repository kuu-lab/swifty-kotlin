#if canImport(Testing)
import Dispatch
import Foundation
@testable import LSPServer
import Testing

@Suite("LSP.DebounceScheduler")
struct DebounceSchedulerTests {
    private final class Payload: @unchecked Sendable {}

    @Test
    func cancelReleasesPendingCaptureBeforeQueueRuns() throws {
        let queue = DispatchQueue(label: "lsp-debounce-release-test")
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        queue.async {
            entered.signal()
            release.wait()
        }
        var released = false
        defer { if !released { release.signal() } }
        try #require(entered.wait(timeout: .now() + 5) == .success)

        let scheduler = DispatchLSPDebounceScheduler(queue: queue)
        let canceledRan = DispatchSemaphore(value: 0)
        var payload: Payload? = Payload()
        weak var weakPayload = payload
        let task = scheduler.schedule(after: .nanoseconds(0)) { [captured = payload!] in
            withExtendedLifetime(captured) { _ = canceledRan.signal() }
        }
        payload = nil
        #expect(weakPayload != nil)
        task.cancel()
        task.cancel()
        #expect(weakPayload == nil, "Cancel must release captures while the queue is blocked")

        release.signal()
        released = true
        let normalRan = DispatchSemaphore(value: 0)
        let normal = scheduler.schedule(after: .nanoseconds(0)) { _ = normalRan.signal() }
        #expect(normalRan.wait(timeout: .now() + 5) == .success)
        #expect(canceledRan.wait(timeout: .now()) == .timedOut)
        withExtendedLifetime((task, normal)) {}
    }

    @Test
    func pendingOperationIsConsumedOnlyOnceInBothCancelRunOrders() throws {
        let canceledRan = DispatchSemaphore(value: 0)
        let canceled = DispatchLSPPendingOperation { _ = canceledRan.signal() }
        canceled.cancel()
        canceled.cancel()
        canceled.run()
        #expect(canceledRan.wait(timeout: .now()) == .timedOut)

        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let ran = DispatchSemaphore(value: 0)
        let running = DispatchLSPPendingOperation {
            started.signal()
            release.wait()
            ran.signal()
        }
        DispatchQueue.global().async {
            running.run()
            finished.signal()
        }
        var released = false
        defer { if !released { release.signal() } }
        try #require(started.wait(timeout: .now() + 5) == .success)
        // Run already owns the closure. Cancel must neither interrupt it nor
        // retain it in the pending slot, and a second run cannot execute it.
        running.cancel()
        running.run()
        release.signal()
        released = true
        #expect(finished.wait(timeout: .now() + 5) == .success)
        #expect(ran.wait(timeout: .now()) == .success)
        #expect(ran.wait(timeout: .now()) == .timedOut)
        running.run()
        #expect(ran.wait(timeout: .now()) == .timedOut)
    }
}


extension ServerFlowTests {
    @Test
    func debouncedAndImmediateAnalysisShareDiagnosticsAndCancelPendingSave() throws {
        let uri = "file:///tmp/LSPSharedPublish.kt"
        let initial = "fun main() {}\n"
        let broken = "fun broken( {\n    val =\n}\n"
        let recovered = "fun main() { val answer: Int = 42 }\n"
        try LSPTestSupport.withEmptyStdlibArtifact { artifactPath in
            let scheduler = ManualLSPDebounceScheduler()
            let recorder = LSPAnalysisEventRecorder()
            let analyzer = Analyzer(stdlibLibraryPath: artifactPath, analysisEvent: { event in
                recorder.record(event)
            })
            let output = MemoryOutputStream()
            let server = Server(
                connection: JSONRPCConnection(input: MemoryInputStream(Data()), output: output),
                analyzer: analyzer, scheduler: scheduler
            )
            func change(_ version: Int, _ text: String) {
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didChange",
                    params: JSONCoding.toObject(DidChangeTextDocumentParams(
                        textDocument: VersionedTextDocumentIdentifier(uri: uri, version: version),
                        contentChanges: [TextDocumentContentChangeEvent(text: text)]
                    ))!
                ))
            }
            func save(_ text: String?) {
                _ = server.handle(LSPTestSupport.message(
                    method: "textDocument/didSave",
                    params: JSONCoding.toObject(DidSaveTextDocumentParams(
                        textDocument: TextDocumentIdentifier(uri: uri), text: text
                    ))!
                ))
            }
            _ = server.handle(LSPTestSupport.message(
                method: "textDocument/didOpen",
                params: JSONCoding.toObject(DidOpenTextDocumentParams(
                    textDocument: TextDocumentItem(uri: uri, languageId: "kotlin", version: 1, text: initial)
                ))!
            ))

            change(2, broken)
            scheduler.runAll()
            save(nil)
            #expect(recorder.startedTexts == [initial, broken, broken])

            // Saving a current full text invalidates the still-pending edit.
            change(3, broken)
            save(recovered)
            scheduler.runAll()
            #expect(recorder.startedTexts == [initial, broken, broken, recovered])

            let publishes = try LSPTestSupport.decodeMessages(from: output)
                .filter { ($0["method"] as? String) == "textDocument/publishDiagnostics" }
                .map { message in
                    let payload = try #require(message["params"])
                    return try #require(JSONCoding.decode(PublishDiagnosticsParams.self, from: payload))
                }
            try #require(publishes.count == 4)
            #expect(publishes.map(\.version) == [1, 2, 2, 3])
            #expect(publishes.allSatisfy { $0.uri == uri })
            #expect(!publishes[1].diagnostics.isEmpty)
            #expect(publishes[1].diagnostics == publishes[2].diagnostics)
            #expect(publishes[3].diagnostics.isEmpty)
            #expect(analyzer.analysis(for: uri) != nil)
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
#endif
