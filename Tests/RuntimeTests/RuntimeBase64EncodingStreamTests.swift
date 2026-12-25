#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

private final class RuntimeBase64RecordingSink: RuntimeOutputStreamSink {
    var bytes = Data()
    var flushes = 0
    var closes = 0

    func write(_ data: Data) throws { bytes.append(data) }
    func flush() throws { flushes += 1 }
    func close() { closes += 1 }
}

@Suite
struct RuntimeBase64EncodingStreamTests {
    @Test
    func flushKeepsPartialGroupsPendingUntilClose() throws {
        for padded in [true, false] {
            let recording = RuntimeBase64RecordingSink()
            let sink = RuntimeBase64EncodingOutputStreamSink(
                downstream: RuntimeOutputStreamBox(sink: recording),
                alphabet: Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8),
                addPadding: padded
            )
            try sink.write(Data([65]))
            try sink.flush()
            #expect(recording.bytes.isEmpty)
            try sink.write(Data([66]))
            try sink.flush()
            #expect(recording.bytes.isEmpty)
            try sink.write(Data([67]))
            #expect(String(decoding: recording.bytes, as: UTF8.self) == "QUJD")
            try sink.write(Data([68]))
            try sink.flush()
            #expect(String(decoding: recording.bytes, as: UTF8.self) == "QUJD")
            #expect(recording.flushes == 3)
            sink.close()
            #expect(String(decoding: recording.bytes, as: UTF8.self) == (padded ? "QUJDRA==" : "QUJDRA"))
            #expect(recording.flushes == 4)
            #expect(recording.closes == 1)
        }
    }
}
#endif
