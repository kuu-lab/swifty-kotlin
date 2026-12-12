#if canImport(Testing)
import CompilerCore
import Foundation
@testable import LSPServer
import Testing

@Suite("LSP.JSONRPCFrameLeanMigration")
struct JSONRPCFrameLeanMigrationTests {
    private func framedData(header: String, body: String = "") -> Data {
        Data((header + "\r\n\r\n" + body).utf8)
    }

    private func plan(
        _ data: Data, maxBodyBytes: Int = 100, maxHeaderBytes: Int = 100
    ) -> LeanJSONRPCFrameDecision? {
        LeanJSONRPCFrame.plan(for: data, maxBodyBytes: maxBodyBytes, maxHeaderBytes: maxHeaderBytes)
    }

    @Test
    func completeFrameReportsExactConsumePositions() {
        let header = "Content-Length: 2"
        let data = framedData(header: header, body: "{}")
        let bodyStart = header.utf8.count + 4
        #expect(plan(data) == .consumeFrame(
            bodyStart: bodyStart, contentLength: 2, totalNeeded: bodyStart + 2
        ))
    }

    @Test
    func partialHeaderAndBodyReportReadAmounts() {
        #expect(plan(Data("Content-Length: 2\r\n".utf8)) == .needMoreHeader)

        let header = "Content-Length: 3"
        let data = framedData(header: header, body: "{}")
        let bodyStart = header.utf8.count + 4
        #expect(plan(data) == .needBody(
            totalNeeded: bodyStart + 3, bodyStart: bodyStart, contentLength: 3
        ))
    }

    @Test(arguments: [
        "Content-Length: -1",
        "Content-Length: not-a-number",
        "Content-Type: application/vscode-jsonrpc",
    ])
    func malformedOrMissingLengthDropsOnlyTheHeader(header: String) {
        let data = framedData(header: header, body: "ignored")
        #expect(plan(data) == .dropHeader(byteCount: header.utf8.count + 4))
    }

    @Test
    func scansLaterLinesAndPreservesSwiftIntegerForms() {
        let header = "X-Test: 1\ncontent-length: +2"
        let data = framedData(header: header, body: "{}")
        let bodyStart = header.utf8.count + 4
        #expect(plan(data) == .consumeFrame(
            bodyStart: bodyStart, contentLength: 2, totalNeeded: bodyStart + 2
        ))

        let zeroHeader = "Content-Length: -0"
        let zeroData = framedData(header: zeroHeader)
        let zeroBodyStart = zeroHeader.utf8.count + 4
        #expect(plan(zeroData) == .consumeFrame(
            bodyStart: zeroBodyStart, contentLength: 0, totalNeeded: zeroBodyStart
        ))
    }

    @Test
    func oversizedAndOverflowingFramesKeepTheirDistinctPlans() {
        let header = "Content-Length: 17"
        let data = framedData(header: header)
        #expect(plan(data, maxBodyBytes: 16) == .discardFrame(
            headerBytes: header.utf8.count + 4, bodyBytes: 17
        ))

        let overflowingHeader = "Content-Length: \(Int.max)"
        let overflowingData = framedData(header: overflowingHeader)
        #expect(plan(overflowingData, maxBodyBytes: Int.max) == .terminate(reason: 2))
    }

    @Test
    func overlongHeaderWithoutTerminatorTerminates() {
        let data = Data("Content-Length: 1".utf8)
        #expect(plan(data, maxHeaderBytes: 4) == .terminate(reason: 1))
    }

    @Test
    func everyHeaderAndBodySplitPreservesConsecutiveFrames() {
        let first = LSPTestSupport.frame(["method": "first"])
        let second = LSPTestSupport.frame(["method": "second"])
        var combined = first
        combined.append(second)

        for split in 0 ... combined.count {
            let chunks = [
                Data(combined.prefix(split)),
                Data(combined.suffix(from: split)),
            ].filter { !$0.isEmpty }
            let input = MemoryInputStream(chunks: chunks)
            let connection = JSONRPCConnection(input: input, output: MemoryOutputStream())
            #expect((connection.receive()?["method"] as? String) == "first", "split \(split)")
            #expect((connection.receive()?["method"] as? String) == "second", "split \(split)")
            #expect(connection.receive() == nil, "split \(split)")
        }
    }
}
#endif
