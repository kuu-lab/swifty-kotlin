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
        return registerRuntimeObject(RuntimeOutputStreamBox(sink: RuntimeFileHandleOutputStreamSink(fileHandle: fileHandle)))
    }
}
private let readerRefillProbe: @convention(c) (
    Int, Int, Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { reader, buffer, offset, length, outThrown in
    guard let state = runtimeArrayBox(from: reader),
          let destination = runtimeArrayBox(from: buffer)
    else { return -1 }
    let call = state[0]
    state[0] += 1
    state[3] = offset
    state[4] = length
    state[5] = runtimeArrayHasType(
        rawValue: buffer, typeID: runtimeStableNominalTypeID(fqName: "kotlin.CharArray")
    ) ? 1 : 0
    outThrown?.pointee = state[1]
    if state[1] != 0 { return -1 }
    if state[2] != 0 { return 0 }
    let chunk: [Int]
    switch call {
    case 0: chunk = [0x41, 0xD83D]
    case 1: chunk = [0xDE00, 0x0D]
    case 2: chunk = [0x0A, 0x42]
    default: return -1
    }
    let count = min(length, chunk.count)
    for index in 0..<count {
        destination[offset + index] = chunk[index]
    }
    return count
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeKotlinReaderRefillTests {
    private func source(
        failure: Int = 0, zeroCount: Bool = false
    ) -> (RuntimeKotlinReaderCharSource, RuntimeArrayBox) {
        let state = RuntimeArrayBox(length: 6)
        state.elements = [0, failure, zeroCount ? 1 : 0, -1, -1, 0]
        let raw = registerRuntimeObject(state)
        let entry = unsafeBitCast(readerRefillProbe, to: Int.self)
        _ = kk_object_register_vtable_method(raw, RuntimeIoStreamVTableSlot.readerReadChars, entry)
        return (RuntimeKotlinReaderCharSource(readerRaw: raw), state)
    }

    @Test func refillPreservesUtf16AndCrLfAcrossCallbackChunks() {
        let (reader, state) = source()
        #expect(reader.ready())
        #expect(state[0] == 1)
        #expect(state[3] == 0)
        #expect(state[4] == 4096)
        #expect(state[5] == 1)
        #expect(reader.readLine() == "A😀")
        #expect(reader.readLine() == "B")
        #expect(state[0] == 4)
        #expect(reader.readLine() == nil)
        #expect(!reader.ready())
        #expect(reader.read() == -1)
        #expect(reader.thrown == 0)
        #expect(state[0] == 4)
    }

    @Test func readTextDrainsExistingStagingBeforeRequestingKotlinBufferLength() throws {
        let (reader, state) = source()
        #expect(reader.ready())
        #expect(state[0] == 1 && state[4] == 4096)
        #expect(reader.read() == 0x41)
        let remaining = try reader.readText()
        #expect(remaining == runtimeKotlinStringFromUTF16CodeUnits([0xD83D, 0xDE00, 0x0D, 0x0A, 0x42]))
        #expect(state[0] == 4 && state[4] == 8192)
        #expect(reader.thrown == 0)
    }

    @Test func refillFailurePreservesOriginalThrowableAndDoesNotRetry() throws {
        let failure = runtimeAllocateIOException(message: "original reader refill failure")
        let (reader, state) = source(failure: failure)
        #expect(!reader.ready())
        #expect(reader.thrown == failure)
        #expect(reader.readLine() == nil)
        do {
            _ = try reader.readText()
            Issue.record("Expected the original reader failure")
        } catch let error as RuntimeThrownHandle {
            #expect(error.handle == failure)
        }
        #expect(state[0] == 1)
    }

    @Test func refillZeroCountStopsWithoutRetry() throws {
        let (reader, state) = source(zeroCount: true)
        #expect(!reader.ready())
        #expect(reader.read() == -1)
        #expect(try reader.readText() == "")
        #expect(reader.thrown == 0)
        #expect(state[0] == 1)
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

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeBufferedWriterTests {
    // MARK: - STDLIB-IO-FN-010: File.bufferedWriter()

    @Test func testFileBufferedWriterWritesAndTruncatesExistingContent() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "old-content".write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let writerRaw = openBufferedWriter(fileURL.path)
        #expect(writerRaw != 0)

        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("hello"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_new_line(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("world"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_flush(writerRaw, &thrown) == 0)
        #expect(thrown == 0)

        #expect(try String(contentsOf: fileURL, encoding: .utf8) == "hello\nworld")
        #expect(__kk_buffered_writer_close_throwing(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func testFileBufferedWriterCreatesFileWhenMissing() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let writerRaw = openBufferedWriter(fileURL.path)
        #expect(writerRaw != 0)

        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("created"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_flush(writerRaw, &thrown) == 0)
        #expect(thrown == 0)

        #expect(try String(contentsOf: fileURL, encoding: .utf8) == "created")
        #expect(__kk_buffered_writer_close_throwing(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func testFileBufferedWriterWritesUtf8MultibyteContent() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let writerRaw = openBufferedWriter(fileURL.path)
        #expect(writerRaw != 0)

        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("日本語テスト"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_flush(writerRaw, &thrown) == 0)
        #expect(thrown == 0)

        #expect(try String(contentsOf: fileURL, encoding: .utf8) == "日本語テスト")
        #expect(__kk_buffered_writer_close_throwing(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func testPathBufferedWriterWritesAndTruncatesFile() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "old-content".write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let writerRaw = openBufferedWriter(fileURL.path, bufferSize: 2)
        #expect(writerRaw != 0)

        var thrown = 0
        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("alpha"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_new_line(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("beta"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_flush(writerRaw, &thrown) == 0)
        #expect(thrown == 0)

        #expect(try String(contentsOf: fileURL, encoding: .utf8) == "alpha\nbeta")
        #expect(__kk_buffered_writer_close_throwing(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
    }

    // STDLIB-IO-FN-009: OutputStream.bufferedWriter(charset)
    @Test func testOutputStreamBufferedWriterWritesUtf8Bytes() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "old-content".write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let streamRaw = openOutputStream(fileURL.path)
        #expect(streamRaw != 0)

        // charsetRaw = 0 corresponds to UTF-8 (mirrors Charsets.UTF_8).
        let writerRaw = __kk_output_stream_bufferedWriter(streamRaw, 0)
        #expect(writerRaw != 0)

        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("hello"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_new_line(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("world"), &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_flush(writerRaw, &thrown) == 0)
        #expect(thrown == 0)

        #expect(try String(contentsOf: fileURL, encoding: .utf8) == "hello\nworld")
        #expect(__kk_buffered_writer_close_throwing(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func testOutputStreamBufferedWriterDefaultUsesUtf8() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let streamRaw = openOutputStream(fileURL.path)
        #expect(streamRaw != 0)

        // __kk_output_stream_bufferedWriter_default (File's no-charset-arg facade) is gone;
        // charsetRaw = 0 selects the same UTF-8 default on the surviving charset-taking primitive.
        let writerRaw = __kk_output_stream_bufferedWriter(streamRaw, 0)
        #expect(writerRaw != 0)

        #expect(__kk_buffered_writer_write(writerRaw, makeStringRaw("默认 utf-8"), &thrown) == 0)
        #expect(__kk_buffered_writer_flush(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
        #expect(try String(contentsOf: fileURL, encoding: .utf8) == "默认 utf-8")
        #expect(__kk_buffered_writer_close_throwing(writerRaw, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func bufferedWriterFactoryReturnsExistingWrapperBeforeValidatingUnusedSize() throws {
        let source = __kk_string_writer_new_default()
        var thrown = 0
        let buffered = __kk_writer_buffered(source, 2, &thrown)
        try #require(buffered != 0 && buffered != source && thrown == 0)
        for size in [0, -1, Int.min, 4] {
            thrown = runtimeAllocateIOException(message: "previous failure")
            let result = __kk_writer_buffered(buffered, size, &thrown)
            #expect(result == buffered)
            #expect(thrown == 0)
        }
        #expect(__kk_writer_buffered_default(buffered, &thrown) == buffered)
        #expect(thrown == 0)
        for invalid in [0, -1, Int.min] {
            #expect(__kk_writer_buffered(source, invalid, &thrown) == 0)
            let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
            #expect(tryCast(pointer, to: RuntimeIllegalArgumentExceptionBox.self) != nil)
        }
        _ = __kk_buffered_writer_write(buffered, makeStringRaw("abc"), &thrown)
        #expect(thrown == 0)
        _ = __kk_buffered_writer_flush(buffered, &thrown)
        #expect(thrown == 0)
        #expect(runtimeTestStringValue(__kk_string_writer_to_string(source)) == "abc")
    }

    @Test func stringWriterRejectsNegativeCapacityWithJDKMessage() throws {
        for capacity in [-1, Int(Int32.min)] {
            var thrown = 0
            let raw = __kk_string_writer_new(capacity, &thrown)
            #expect(raw == 0)
            let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
            #expect(tryCast(pointer, to: RuntimeIllegalArgumentExceptionBox.self) != nil)
            #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Negative buffer size")
        }
    }

    @Test func testFileHandleSinkPreservesWriteFailureAndIdempotentClose() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        let stream = RuntimeOutputStreamBox(sink: RuntimeFileHandleOutputStreamSink(fileHandle: handle))
        let writer = registerRuntimeObject(RuntimeBufferedWriterBox(stream: stream, charsetTag: .utf8, bufferSize: 1))
        // Simulate an ordinary underlying I/O failure, not a closed Writer.
        try handle.close()
        var thrown = 0
        _ = __kk_buffered_writer_write(writer, makeStringRaw("x"), &thrown)
        #expect(runtimeThrowableBox(from: thrown) != nil)
        _ = __kk_buffered_writer_close_throwing(writer, &thrown)
        #expect(runtimeThrowableBox(from: thrown) != nil)
        _ = __kk_buffered_writer_close_throwing(writer, &thrown)
        #expect(thrown == 0)
        #expect(try Data(contentsOf: file).isEmpty)
    }

    private func makeStringRaw(_ value: String) -> Int {
        let bytes = Array(value.utf8)
        return bytes.withUnsafeBufferPointer { buffer in
            let baseAddress = buffer.baseAddress ?? UnsafePointer<UInt8>(bitPattern: 0x1)!
            return Int(bitPattern: kk_string_from_utf8(baseAddress, Int32(bytes.count)))
        }
    }

    /// Fixture replacement for the removed `kk_path_bufferedWriter`/`kk_path_writer`
    /// (CLEANUP-STUB-115): creates/truncates `path`, then uses the production
    /// UTF-8 buffered output-stream writer with the same real file handle.
    private func openBufferedWriter(_ path: String, bufferSize: Int = 8192) -> Int {
        if !FileManager.default.fileExists(atPath: path) {
            _ = FileManager.default.createFile(atPath: path, contents: Data())
        }
        guard let fileHandle = try? FileHandle(forWritingTo: URL(fileURLWithPath: path)) else {
            return 0
        }
        fileHandle.truncateFile(atOffset: 0)
        let stream = RuntimeOutputStreamBox(sink: RuntimeFileHandleOutputStreamSink(fileHandle: fileHandle))
        return registerRuntimeObject(RuntimeBufferedWriterBox(stream: stream, charsetTag: .utf8, bufferSize: bufferSize))
    }

    /// Fixture replacement for the removed `kk_path_outputStream` (CLEANUP-STUB-115).
    private func openOutputStream(_ path: String) -> Int {
        if !FileManager.default.fileExists(atPath: path) {
            _ = FileManager.default.createFile(atPath: path, contents: Data())
        }
        guard let fileHandle = try? FileHandle(forWritingTo: URL(fileURLWithPath: path)) else {
            return 0
        }
        fileHandle.truncateFile(atOffset: 0)
        return registerRuntimeObject(RuntimeOutputStreamBox(sink: RuntimeFileHandleOutputStreamSink(fileHandle: fileHandle)))
    }
}
