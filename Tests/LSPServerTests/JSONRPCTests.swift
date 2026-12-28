#if canImport(Testing)
import Foundation
import CompilerCore
@testable import LSPServer
import Testing

@Suite("LSP.JSONRPC")
struct JSONRPCTests {
    @Test
    func leanFrameFacadeRetainsEveryActionAndFieldOrder() {
        let cases: [(String, Int, Int, LeanJSONRPCFrameDecision)] = [
            ("", 100, 100, .needMoreHeader),
            ("x", 100, 0, .terminate(reason: 1)),
            ("", 100, -1, .terminate(reason: 1)),
            ("Content-Length: -1\r\n\r\n{}", 100, 100, .dropHeader(byteCount: 22)),
            ("Content-Length: 2\r\n\r\n{}", 1, 100, .discardFrame(headerBytes: 21, bodyBytes: 2)),
            ("Content-Length: 3\r\n\r\n{}", 100, 100, .needBody(totalNeeded: 24, bodyStart: 21, contentLength: 3)),
            ("Content-Length: 2\r\n\r\n{}", 100, 100, .consumeFrame(bodyStart: 21, contentLength: 2, totalNeeded: 23)),
            ("Content-Length: \(Int.max)\r\n\r\n", Int.max, 100, .terminate(reason: 2)),
        ]
        for (text, maxBody, maxHeader, expected) in cases {
            #expect(LeanJSONRPCFrame.plan(
                for: Data(text.utf8), maxBodyBytes: maxBody, maxHeaderBytes: maxHeader
            ) == expected)
        }
    }

    @Test
    func acceptsFrameAtOrBelowMaxBodyBytes() {
        let connection = JSONRPCConnection(
            input: MemoryInputStream(LSPTestSupport.frame(["x": 1])),
            output: MemoryOutputStream(),
            maxBodyBytes: 16
        )

        let received = connection.receive()
        #expect((received?["x"] as? Int) == 1)
        #expect(connection.receive() == nil)
    }

    @Test
    func roundTripSingleMessage() {
        let message: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": ["rootUri": "file:///tmp"],
        ]
        let input = MemoryInputStream(LSPTestSupport.frame(message))
        let connection = JSONRPCConnection(input: input, output: MemoryOutputStream())

        let received = connection.receive()
        #expect((received?["method"] as? String) == "initialize")
        #expect((received?["id"] as? Int) == 1)
        #expect(connection.receive() == nil, "Stream should be exhausted after one message")
    }

    @Test
    func readsMultipleMessagesAcrossChunkBoundaries() {
        let first = LSPTestSupport.frame(["jsonrpc": "2.0", "method": "a"])
        let second = LSPTestSupport.frame(["jsonrpc": "2.0", "method": "b"])
        var combined = first
        combined.append(second)
        let mid = combined.count / 2
        let chunks = [combined.prefix(mid), combined.suffix(from: mid)].map { Data($0) }

        let connection = JSONRPCConnection(input: MemoryInputStream(chunks: chunks), output: MemoryOutputStream())
        #expect((connection.receive()?["method"] as? String) == "a")
        #expect((connection.receive()?["method"] as? String) == "b")
        #expect(connection.receive() == nil)
    }

    @Test
    func sendProducesParseableFrame() {
        let output = MemoryOutputStream()
        let connection = JSONRPCConnection(input: MemoryInputStream(Data()), output: output)
        connection.send(["jsonrpc": "2.0", "id": 7, "result": NSNull()])

        let text = String(decoding: output.data, as: UTF8.self)
        #expect(text.hasPrefix("Content-Length: "), "Frame must start with the header")

        let messages = LSPTestSupport.decodeMessages(from: output)
        #expect(messages.count == 1)
        #expect((messages.first?["id"] as? Int) == 7)
    }

    @Test
    func dropsNegativeContentLengthAndRecovers() {
        let invalid = Data("Content-Length: -1\r\n\r\n".utf8)
        let valid = LSPTestSupport.frame(["x": 1])
        let connection = JSONRPCConnection(
            input: MemoryInputStream(chunks: [invalid + valid]),
            output: MemoryOutputStream()
        )

        #expect((connection.receive()?["x"] as? Int) == 1)
        #expect(connection.receive() == nil)
    }

    @Test
    func dropsOversizedContentLengthAndRecovers() {
        let oversizedBody = Data("{\"note\":\"line1\r\n\r\nContent-Length: 999\r\n\r\nline2\"}".utf8)
        let oversized = Data("Content-Length: \(oversizedBody.count)\r\n\r\n".utf8) + oversizedBody
        let valid = LSPTestSupport.frame(["x": 1])
        let connection = JSONRPCConnection(
            input: MemoryInputStream(chunks: [oversized + valid]),
            output: MemoryOutputStream(),
            maxBodyBytes: 16
        )

        #expect((connection.receive()?["x"] as? Int) == 1)
        #expect(connection.receive() == nil)
    }

    @Test
    func dropsNonNumericContentLengthAndRecovers() {
        let malformed = Data("Content-Length: not-a-number\r\n\r\n".utf8)
        let valid = LSPTestSupport.frame(["x": 1])
        let connection = JSONRPCConnection(
            input: MemoryInputStream(chunks: [malformed + valid]),
            output: MemoryOutputStream()
        )

        #expect((connection.receive()?["x"] as? Int) == 1)
        #expect(connection.receive() == nil)
    }

    @Test
    func nearIntMaxContentLengthDoesNotTrap() {
        let header = Data("Content-Length: 9223372036854775807\r\n\r\n".utf8)
        let connection = JSONRPCConnection(
            input: MemoryInputStream(header),
            output: MemoryOutputStream()
        )

        #expect(connection.receive() == nil)
    }

    @Test
    func returnsNilWhenHeaderTerminatorMissingPastMaxHeaderBytes() {
        let chunks: [Data] = [
            Data("Content-Length: 1".utf8),
            Data("Content-Length: 2".utf8),
            Data("Content-Length: 3".utf8),
        ]
        let connection = JSONRPCConnection(
            input: MemoryInputStream(chunks: chunks),
            output: MemoryOutputStream(),
            maxHeaderBytes: 16
        )

        #expect(connection.receive() == nil)
    }

    @Test
    func fragmentedMalformedBodySkipsToNextFrameAndTruncatedBodyEndsStream() {
        let malformed = Data("Content-Length: 4\r\n\r\n{bad".utf8)
        let valid = LSPTestSupport.frame(["x": 42])
        let truncated = Data("Content-Length: 10\r\n\r\n{}".utf8)
        let bytes = malformed + valid + truncated
        for width in [1, 2, 3, 7, bytes.count] {
            let chunks = stride(from: 0, to: bytes.count, by: width).map {
                Data(bytes.dropFirst($0).prefix(width))
            }
            let connection = JSONRPCConnection(
                input: MemoryInputStream(chunks: chunks),
                output: MemoryOutputStream()
            )
            #expect((connection.receive()?["x"] as? Int) == 42, "width \(width)")
            #expect(connection.receive() == nil, "width \(width)")
            #expect(connection.receive() == nil, "width \(width)")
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

extension JSONRPCTests {
    @Test(arguments: [1, 2, 3, 7])
    func fragmentedHeadersPreserveRecoveryAndBodyLimit(chunkSize: Int) {
        let malformed = Data("Content-Length: invalid\r\n\r\n".utf8)
        let oversizedBody = Data("{\"oversized\":true}".utf8)
        let oversized = Data("Content-Length: \(oversizedBody.count)\r\n\r\n".utf8) + oversizedBody
        let valid = LSPTestSupport.frame(["x": 1])
        let second = LSPTestSupport.frame(["x": 2])
        let bytes = malformed + oversized + valid + second
        let chunks = stride(from: 0, to: bytes.count, by: chunkSize).map { offset in
            Data(bytes.dropFirst(offset).prefix(chunkSize))
        }
        let connection = JSONRPCConnection(
            input: MemoryInputStream(chunks: chunks),
            output: MemoryOutputStream(),
            maxBodyBytes: 7
        )
        #expect(connection.receive()?["x"] as? Int == 1)
        #expect(connection.receive()?["x"] as? Int == 2)
        #expect(connection.receive() == nil)
    }

    @Test
    func fragmentedHeaderLimitPreservesStrictBoundaryAndReadOrder() {
        let header = Data("Content-Length: 7".utf8)
        let terminator = Data("\r\n\r\n".utf8)
        let body = Data("{\"x\":1}".utf8)
        let fragments = header.map { Data([$0]) }
        let limits = header.count

        // A completed header takes precedence over the size limit in the Lean plan.
        let accepted = JSONRPCConnection(
            input: MemoryInputStream(chunks: fragments + [terminator, body]),
            output: MemoryOutputStream(),
            maxBodyBytes: 7,
            maxHeaderBytes: limits
        )
        #expect(accepted.receive()?["x"] as? Int == 1)
        #expect(accepted.receive() == nil)

        // An incomplete buffer terminates only once it strictly exceeds the limit,
        // without consuming the next chunk in the underlying stream.
        let next = LSPTestSupport.frame(["x": 3])
        let input = MemoryInputStream(chunks: fragments + [Data([13]), next])
        let rejected = JSONRPCConnection(
            input: input,
            output: MemoryOutputStream(),
            maxHeaderBytes: limits
        )
        #expect(rejected.receive() == nil)
        #expect(input.readChunk() == next)
    }

    @Test(arguments: [1, 2, 3])
    func fragmentedIncompleteHeaderEOF(chunkSize: Int) {
        let bytes = Data("Content-Length: 7\r\n\r".utf8)
        let chunks = stride(from: 0, to: bytes.count, by: chunkSize).map { offset in
            Data(bytes.dropFirst(offset).prefix(chunkSize))
        }
        let connection = JSONRPCConnection(
            input: MemoryInputStream(chunks: chunks),
            output: MemoryOutputStream(),
            maxHeaderBytes: bytes.count
        )
        #expect(connection.receive() == nil)
    }
}

#endif
