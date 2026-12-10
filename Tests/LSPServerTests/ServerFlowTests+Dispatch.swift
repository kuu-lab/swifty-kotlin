#if canImport(Testing)
import Foundation
@testable import LSPServer
import Testing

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
#endif
