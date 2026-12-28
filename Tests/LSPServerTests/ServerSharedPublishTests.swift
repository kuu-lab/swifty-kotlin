#if canImport(Testing)
import Foundation
@testable import LSPServer
import Testing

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
}
#endif
