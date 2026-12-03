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

    private func legacyHeaderTerminator(in data: Data) -> Int? {
        data.withUnsafeBytes { raw -> Int? in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard bytes.count >= 4 else { return nil }
            for index in 0 ..< bytes.count - 3 {
                if bytes[index] == 0x0D, bytes[index + 1] == 0x0A,
                   bytes[index + 2] == 0x0D, bytes[index + 3] == 0x0A
                {
                    return index
                }
            }
            return nil
        }
    }

    private func legacyContentLength(in headerData: Data) -> Int? {
        let text = String(decoding: headerData, as: UTF8.self)
        for rawLine in text.split(whereSeparator: { $0 == "\r" || $0 == "\n" }) {
            let parts = rawLine.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            if name == "content-length" {
                return Int(parts[1].trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    private func legacyPlan(
        _ data: Data, maxBodyBytes: Int, maxHeaderBytes: Int
    ) -> LeanJSONRPCFrameDecision {
        guard let headerOffset = legacyHeaderTerminator(in: data) else {
            return data.count > maxHeaderBytes ? .terminate(reason: 1) : .needMoreHeader
        }
        let bodyStart = headerOffset + 4
        guard let contentLength = legacyContentLength(in: Data(data.prefix(headerOffset))),
              contentLength >= 0
        else {
            return .dropHeader(byteCount: bodyStart)
        }
        if contentLength > maxBodyBytes {
            return .discardFrame(headerBytes: bodyStart, bodyBytes: contentLength)
        }
        let (totalNeeded, overflowed) = bodyStart.addingReportingOverflow(contentLength)
        if overflowed {
            return .terminate(reason: 2)
        }
        return data.count < totalNeeded
            ? .needBody(totalNeeded: totalNeeded, bodyStart: bodyStart, contentLength: contentLength)
            : .consumeFrame(bodyStart: bodyStart, contentLength: contentLength, totalNeeded: totalNeeded)
    }

    private func parityData(header: String, body: String = "") -> Data {
        Data((header + "\r\n\r\n" + body).utf8)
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
    func leanPlanMatchesLegacySwiftDecisionAcrossFramingCases() {
        struct Case {
            var name: String
            var data: Data
            var maxBody = 100
            var maxHeader = 100
        }

        var cases = [
            Case(name: "empty", data: Data()),
            Case(name: "partial header", data: Data("Content-Length: 2\r\n".utf8)),
            Case(name: "valid", data: parityData(header: "Content-Length: 2", body: "{}")),
            Case(name: "partial body", data: parityData(header: "Content-Length: 3", body: "{}")),
            Case(name: "uppercase name", data: parityData(header: "CONTENT-LENGTH: 2", body: "{}")),
            Case(name: "whitespace", data: parityData(header: "Content-Length :\t+2 ", body: "{}")),
            Case(name: "unicode whitespace", data: parityData(header: "Content-Length\u{2003}:\u{00a0}2\u{3000}", body: "{}")),
            Case(name: "negative zero", data: parityData(header: "Content-Length: -0")),
            Case(name: "negative", data: parityData(header: "Content-Length: -1", body: "{}")),
            Case(name: "nonnumeric", data: parityData(header: "Content-Length: no", body: "{}")),
            Case(name: "multiple colons", data: parityData(header: "Content-Length::2", body: "{}")),
            Case(name: "missing", data: parityData(header: "Content-Type: text", body: "{}")),
            Case(
                name: "empty value falls through to later valid header",
                data: parityData(header: "Content-Length:\nContent-Length: 2", body: "{}")
            ),
            Case(
                name: "invalid first length does not fall through",
                data: parityData(header: "Content-Length: no\nContent-Length: 2", body: "{}")
            ),
            Case(name: "int maximum", data: parityData(header: "Content-Length: \(Int.max)"), maxBody: Int.max),
            Case(name: "int minimum", data: parityData(header: "Content-Length: \(Int.min)")),
            Case(name: "oversized", data: parityData(header: "Content-Length: 17"), maxBody: 16),
            Case(name: "negative body limit", data: parityData(header: "Content-Length: 0"), maxBody: -1),
            Case(name: "negative header limit", data: Data(), maxHeader: -1),
        ]
        cases.append(Case(
            name: "overlong header",
            data: Data("Content-Length: 1".utf8),
            maxHeader: 4
        ))

        for testCase in cases {
            #expect(
                plan(testCase.data, maxBodyBytes: testCase.maxBody, maxHeaderBytes: testCase.maxHeader) ==
                    legacyPlan(
                        testCase.data,
                        maxBodyBytes: testCase.maxBody,
                        maxHeaderBytes: testCase.maxHeader
                    ),
                Comment(rawValue: testCase.name)
            )
        }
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
