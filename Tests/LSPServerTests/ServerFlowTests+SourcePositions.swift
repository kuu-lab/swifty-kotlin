#if canImport(Testing)
import Foundation
@testable import LSPServer
import Testing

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
#endif
