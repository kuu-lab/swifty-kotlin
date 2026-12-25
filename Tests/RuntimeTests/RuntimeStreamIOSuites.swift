#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeStreamTests {
    // NOTE (CLEANUP-STUB-107): This suite used to also cover
    // testInputStreamReadAvailableSkipAndClose, testInputStreamReadIntoByteArrayLikeBuffer,
    // testInputStreamCopyToTransfersBytesAndReturnsCount, and
    // testInputStreamCopyToEmptyStreamReturnsZero. Their fixtures built a File-backed
    // InputStream via the now-deleted `__kk_file_inputStream` (File's own member facade).
    // There is no (other) replacement entry point for constructing a file-backed
    // InputStream. Rather than invent a new production API or reach for a materially
    // different fixture, those four tests were deleted; see the task report for what
    // alive primitives lost coverage as a result and the alternatives that were
    // considered but not applied.
    //
    // NOTE (CLEANUP-STUB-115): the OutputStream fixture below used to go through
    // `kk_path_new`/`kk_path_outputStream` (`kotlin.io.path.Path`'s runtime
    // primitives) to obtain a file-backed `RuntimeOutputStreamBox`. Path's synthetic
    // stubs and its Runtime `kk_path_*` cdecls were removed entirely, so the fixture
    // now opens the `FileHandle` and boxes it directly — the same construction
    // `kk_path_outputStream` used to perform internally.

    @Test func testOutputStreamWriteByteAndBytesPersistToFile() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let streamRaw = openOutputStream(fileURL.path)
        #expect(streamRaw != 0)

        _ = __kk_output_stream_write_byte(streamRaw, 65, &thrown)
        let bytesRaw = registerRuntimeObject(RuntimeListBox(elements: [66, 67]))
        _ = __kk_output_stream_write_bytes(streamRaw, bytesRaw, &thrown)
        _ = __kk_output_stream_flush(streamRaw, &thrown)
        _ = __kk_output_stream_close_throwing(streamRaw, &thrown)
        #expect(thrown == 0)

        let contents = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(contents == "ABC")
    }

    @Test(arguments: [false, true])
    func testOutputStreamWritesRawAndBoxedListBytes(boxed: Bool) throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let values = [104, 105, 106, 0, 127, 128, 255, -1, 256]
        let elements = boxed ? values.map(kk_box_int) : values
        let bytesRaw = registerRuntimeObject(RuntimeListBox(elements: elements))
        let streamRaw = openOutputStream(fileURL.path)
        var thrown = 0
        _ = __kk_output_stream_write_bytes(streamRaw, bytesRaw, &thrown)
        #expect(thrown == 0)
        _ = __kk_output_stream_close_throwing(streamRaw, &thrown)
        #expect(thrown == 0)

        #expect(try Data(contentsOf: fileURL) == Data([104, 105, 106, 0, 127, 128, 255, 255, 0]))
    }

    @Test func testOutputStreamWritesByteArrayAndEmptyBuffers() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let array = RuntimeArrayBox(length: 5)
        for (index, value) in [104, 105, 106, -128, -1].enumerated() {
            array[index] = value
        }
        let streamRaw = openOutputStream(fileURL.path)
        var thrown = 0
        for buffer in [
            registerRuntimeObject(array),
            registerRuntimeObject(RuntimeArrayBox(length: 0)),
            registerRuntimeObject(RuntimeListBox(elements: [])),
        ] {
            _ = __kk_output_stream_write_bytes(streamRaw, buffer, &thrown)
            #expect(thrown == 0)
        }
        _ = __kk_output_stream_close_throwing(streamRaw, &thrown)
        #expect(thrown == 0)

        #expect(try Data(contentsOf: fileURL) == Data([104, 105, 106, 128, 255]))
    }

    private func openOutputStream(_ path: String) -> Int {
        if !FileManager.default.fileExists(atPath: path) {
            _ = FileManager.default.createFile(atPath: path, contents: Data())
        }
        guard let fileHandle = try? FileHandle(forWritingTo: URL(fileURLWithPath: path)) else {
            return 0
        }
        fileHandle.truncateFile(atOffset: 0)
        return registerRuntimeObject(RuntimeOutputStreamBox(fileHandle: fileHandle))
    }
}
#endif

import Foundation
@testable import Runtime
import Testing
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeStandardInputTests {
    @Test
    func stdioBytesSkipBulkReadsAndEOFPreserveInputStreamContract() throws {
        let stream = try makeStream([65, 66, 255, 128])
        defer { stream.close() }
        let raw = registerRuntimeObject(stream)
        var thrown = 0
        #expect(__kk_input_stream_read(raw, &thrown) == 65)
        #expect(thrown == 0)
        #expect(__kk_input_stream_skip(raw, 1, &thrown) == 1)
        #expect(thrown == 0)
        let buffer = RuntimeListBox(elements: [0, 0])
        let bufferRaw = registerRuntimeObject(buffer)
        #expect(__kk_input_stream_read_bytes(raw, bufferRaw, &thrown) == 1)
        #expect(buffer[0] == -1)
        #expect(thrown == 0)
        #expect(stream.readAllBytes() == [-128])
        #expect(stream.readError == nil)
        #expect(__kk_input_stream_read(raw, &thrown) == -1)
        #expect(__kk_input_stream_read(raw, &thrown) == -1)
        #expect(thrown == 0)
    }

    @Test
    func emptyBulkReadReturnsZeroAndClosedStreamRaisesIOException() throws {
        let stream = try makeStream([])
        let raw = registerRuntimeObject(stream)
        let empty = registerRuntimeObject(RuntimeListBox(elements: []))
        var thrown = 0
        #expect(__kk_input_stream_read_bytes(raw, empty, &thrown) == 0)
        #expect(thrown == 0)
        stream.close()
        stream.close()
        #expect(__kk_input_stream_read(raw, &thrown) == -1)
        #expect(thrown != 0)
        let error = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        #expect(tryCast(error, to: RuntimeIOExceptionBox.self) != nil)
    }

    @Test
    func constructionDoesNotConsumeInputAndDrainingUsesCurrentPosition() throws {
        let file = try #require(tmpfile())
        fputc(65, file)
        fputc(255, file)
        rewind(file)
        let stream = RuntimeStdioInputStreamBox(stream: file)
        defer { stream.close() }
        #expect(ftell(file) == 0)
        #expect(stream.available() == 0)
        #expect(ftell(file) == 0)
        #expect(stream.readByte() == 65)
        #expect(stream.drainRemaining() == Data([255]))
        #expect(stream.readByte() == -1)
        #expect(stream.readError == nil)
    }

    private func makeStream(_ bytes: [UInt8]) throws -> RuntimeStdioInputStreamBox {
        let file = try #require(tmpfile())
        for byte in bytes {
            fputc(Int32(byte), file)
        }
        rewind(file)
        return RuntimeStdioInputStreamBox(stream: file)
    }
}
