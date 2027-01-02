import Foundation
@testable import Runtime
import Testing

private let readerReadProbe: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, buffer, offset, count, thrown in
    guard let state = runtimeArrayBox(from: raw), let target = runtimeArrayBox(from: buffer) else { return -1 }
    state[0] += 1
    if count == 2 || state[2] != 0 {
        thrown?.pointee = state[1]
        return -1
    }
    thrown?.pointee = 0
    if count == 0 { return 0 }
    target[offset] = 0xD800
    return 1
}

private let readerTextSizeProbe: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, buffer, offset, count, thrown in
    guard let state = runtimeArrayBox(from: raw), let target = runtimeArrayBox(from: buffer) else { return -1 }
    let call = state[0]
    state[0] += 1
    if call < 3 { state[2 + call] = count }
    thrown?.pointee = 0
    if call != 0 {
        thrown?.pointee = state[1]
        return -1
    }
    guard offset >= 0, count >= 3, offset <= target.count - 3 else { return -1 }
    target[offset] = 65
    target[offset + 1] = 0xD800
    target[offset + 2] = 0
    return 3
}
private let readerCopySizeProbe: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, buffer, offset, length, thrown in
    guard let state = runtimeArrayBox(from: raw), let target = runtimeArrayBox(from: buffer) else { return -1 }
    thrown?.pointee = 0
    state[0] += 1
    let units = [65, 0xD800, 0]
    let count = min(length, units.count - state[1])
    if count == 0 { return -1 }
    for index in 0 ..< count { target[offset + index] = units[state[1] + index] }
    state[1] += count
    return count
}

private let readerTextCloseProbe: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    if let state = runtimeArrayBox(from: raw) { state[5] += 1 }
    thrown?.pointee = 0
    return 0
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeReaderVirtualBridgeTests {
    @Test func nativeRangeReadPreservesZeroPartialEOFAndBounds() throws {
        let stream = registerRuntimeObject(RuntimeInputStreamBox(data: Data("AB".utf8)))
        let reader = __kk_input_stream_reader_new(stream)
        let destination = runtimeMakeArrayRaw([122, 122, 122, 122])
        let buffer = try #require(runtimeArrayBox(from: destination))
        var thrown = -1
        #expect(__kk_reader_read_range(reader, destination, 4, 0, &thrown) == 0)
        #expect(thrown == 0 && buffer.elements == [122, 122, 122, 122])
        #expect(__kk_reader_read_range(reader, destination, 1, 3, &thrown) == 2)
        #expect(thrown == 0 && buffer.elements == [122, 65, 66, 122])
        thrown = -1
        #expect(__kk_reader_read_range(reader, destination, 0, 1, &thrown) == -1)
        #expect(thrown == 0 && buffer.elements == [122, 65, 66, 122])
        #expect(__kk_reader_read_range(reader, destination, 3, 2, &thrown) == -1)
        let failure = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIndexOutOfBoundsExceptionBox.self))
        #expect(buffer.elements == [122, 65, 66, 122])
    }

    @Test func wholeReadDispatchesEvenEmptyBuffersAndPreservesOriginalThrowable() throws {
        let failure = runtimeAllocateIllegalArgumentException(message: "source failure")
        let raw = runtimeMakeArrayRaw([0, failure, 0])
        let state = try #require(runtimeArrayBox(from: raw))
        let child = runtimeStableNominalTypeID(fqName: "test.ReaderVirtualBridge")
        let parent = runtimeStableNominalTypeID(fqName: "java.io.Reader")
        runtimeRegisterObjectType(rawValue: raw, classID: child)
        _ = kk_type_register_super(Int(child), Int(parent))
        _ = kk_object_register_vtable_method(raw, 0, unsafeBitCast(readerReadProbe, to: Int.self))
        let destination = runtimeMakeArrayRaw([122, 122, 122, 122])
        let buffer = try #require(runtimeArrayBox(from: destination))
        var thrown = 0
        #expect(__kk_reader_read(raw, destination, &thrown) == 1)
        #expect(thrown == 0 && state[0] == 1 && buffer[0] == 0xD800)
        #expect(__kk_reader_read_range(raw, destination, 2, 1, &thrown) == 1)
        #expect(thrown == 0 && state[0] == 2 && buffer[2] == 0xD800)
        let empty = runtimeMakeArrayRaw([])
        #expect(__kk_reader_read(raw, empty, &thrown) == 0)
        #expect(thrown == 0 && state[0] == 3)
        let two = runtimeMakeArrayRaw([0, 0])
        #expect(__kk_reader_read(raw, two, &thrown) == -1)
        #expect(thrown == failure && state[0] == 4)
        state[2] = 1
        #expect(__kk_reader_read(raw, empty, &thrown) == -1)
        #expect(thrown == failure && state[0] == 5)
    }

    @Test(arguments: [false, true])
    func readTextUsesKotlinCallbackChunkLengthAndPreservesFailure(fails: Bool) throws {
        let failure = fails ? runtimeAllocateIOException(message: "original reader text failure") : 0
        let raw = runtimeMakeArrayRaw([0, failure, -1, -1, -1, 0])
        let state = try #require(runtimeArrayBox(from: raw))
        let child = runtimeStableNominalTypeID(fqName: "test.ReaderTextSize")
        let parent = runtimeStableNominalTypeID(fqName: "java.io.Reader")
        runtimeRegisterObjectType(rawValue: raw, classID: child)
        _ = kk_type_register_super(Int(child), Int(parent))
        _ = kk_object_register_vtable_method(raw, RuntimeIoStreamVTableSlot.readerReadChars,
            unsafeBitCast(readerTextSizeProbe, to: Int.self))
        _ = kk_object_register_itable_iface(raw, Int(runtimeStableNominalTypeID(fqName: "java.io.Closeable")), 0)
        _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(readerTextCloseProbe, to: Int.self))
        var thrown = 0
        let text = __kk_reader_readText(raw, &thrown)
        #expect(state[0] == 2 && state[5] == 0)
        let observedSizes: [Int] = [state[2], state[3]]
        #expect(observedSizes == [8192, 8192])
        if fails {
            #expect(text == 0 && thrown == failure)
        } else {
            #expect(thrown == 0)
            #expect(runtimeStringUTF16CodeUnits(text) == [65, 0xD800, 0])
            let remaining = __kk_reader_readText(raw, &thrown)
            #expect(thrown == 0 && runtimeStringUTF16CodeUnits(remaining).isEmpty)
            #expect(state[0] == 3 && state[5] == 0)
            #expect(state[4] == 8192)
        }
    }

    @Test(arguments: [false, true], [2, 4])
    func copyToKeepsFullChunkAndTailWriteCounts(sourceBacked: Bool, size: Int) throws {
        for closed in [false, true] {
            let reader: Int
            let stateRaw = runtimeMakeArrayRaw([0, 0, -1, -1, -1, 0])
            let state = try #require(runtimeArrayBox(from: stateRaw))
            if sourceBacked {
                let child = runtimeStableNominalTypeID(fqName: "test.ReaderCopyTo")
                runtimeRegisterObjectType(rawValue: stateRaw, classID: child)
                _ = kk_type_register_super(Int(child), Int(runtimeStableNominalTypeID(fqName: "java.io.Reader")))
                _ = kk_object_register_vtable_method(stateRaw, RuntimeIoStreamVTableSlot.readerReadChars,
                    unsafeBitCast(readerCopySizeProbe, to: Int.self))
                reader = stateRaw
            } else {
                reader = __kk_input_stream_reader_new(registerRuntimeObject(RuntimeInputStreamBox(data: Data("ABC".utf8))))
            }
            let destination = __kk_string_writer_new_default()
            var thrown = -1
            let writer = __kk_writer_buffered(destination, 1, &thrown)
            #expect(thrown == 0)
            if closed {
                _ = __kk_buffered_writer_close_throwing(writer, &thrown)
                #expect(thrown == 0)
            }
            thrown = -1
            let count = __kk_reader_copyTo(reader, writer, size, &thrown)
            #expect(kk_unbox_long(count) == (closed && size == 2 ? 2 : 3))
            if closed {
                let failure = try #require(runtimeThrowableBox(from: thrown))
                #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIOExceptionBox.self))
                #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(destination)).isEmpty)
            } else {
                #expect(thrown == 0)
                _ = __kk_buffered_writer_flush(writer, &thrown)
                #expect(thrown == 0)
                let expected: [UInt16] = sourceBacked ? [65, 0xD800, 0] : [65, 66, 67]
                #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(destination)) == expected)
            }
            if sourceBacked {
                #expect(state[0] == (closed ? 1 : (size == 2 ? 3 : 2)))
                #expect(state[5] == 0)
            }
        }
    }


}

#if canImport(Testing)
@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeWriterRangeBridgeTests {
    private func chars(_ units: [UInt16]) -> Int {
        let raw = kk_array_new(units.count)
        for (index, unit) in units.enumerated() {
            _ = kk_array_set(raw, index, Int(unit), nil)
        }
        return raw
    }

    @Test(arguments: [false, true])
    func readerCopyAndFlushUseTheSelectedWriterBox(buffered: Bool) throws {
        let source = registerRuntimeObject(RuntimeInputStreamBox(data: Data("ABC".utf8)))
        let reader = __kk_input_stream_reader_new(source)
        let stringWriter = __kk_string_writer_new_default()
        var thrown = -1
        let writer = buffered ? __kk_writer_buffered(stringWriter, 16, &thrown) : stringWriter
        #expect(kk_unbox_long(__kk_reader_copyTo(reader, writer, 0, &thrown)) == 0)
        let failure = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIllegalArgumentExceptionBox.self))
        #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)).isEmpty)
        #expect(kk_unbox_long(__kk_reader_copyTo(reader, writer, 2, &thrown)) == 3 && thrown == 0)
        let beforeFlush: [UInt16] = buffered ? [] : [65, 66, 67]
        #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == beforeFlush)
        #expect(__kk_buffered_writer_flush(writer, &thrown) == 0 && thrown == 0)
        #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == [65, 66, 67])
        #expect(kk_unbox_long(__kk_reader_copyTo_default(reader, writer, &thrown)) == 0 && thrown == 0)
    }

    @Test(arguments: [false, true])
    func checkedRangePreservesUTF16AndClosedOrdering(buffered: Bool) throws {
        let stringWriter = __kk_string_writer_new_default()
        var thrown = -1
        let writer = buffered ? __kk_writer_buffered(stringWriter, 1, &thrown) : stringWriter
        if buffered { #expect(thrown == 0) }
        let data = chars([0x0041, 0xD83D, 0xDE00, 0xD800, 0x0042])
        #expect(__kk_buffered_writer_write_range(writer, data, 1, 3, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_flush(writer, &thrown) == 0)
        #expect(thrown == 0)
        let expected: [UInt16] = [0xD83D, 0xDE00, 0xD800]
        #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == expected)
        #expect(__kk_buffered_writer_write_range(writer, data, 5, 0, &thrown) == 0)
        #expect(thrown == 0)
        for (offset, length) in [(-1, 1), (0, -1), (5, 1), (Int.max, 1), (0, Int.max)] {
            #expect(__kk_buffered_writer_write_range(writer, data, offset, length, &thrown) == 0)
            let failure = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIndexOutOfBoundsExceptionBox.self))
            #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == expected)
        }
        _ = __kk_buffered_writer_close_throwing(writer, &thrown)
        #expect(thrown == 0)
        _ = __kk_buffered_writer_write_range(writer, data, -1, 1, &thrown)
        let failure = try #require(runtimeThrowableBox(from: thrown))
        if buffered {
            #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIOExceptionBox.self))
            _ = __kk_buffered_writer_write_range(writer, data, 5, 0, &thrown)
            let closed = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(closed, RuntimeIOExceptionBox.self))
        } else {
            #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIndexOutOfBoundsExceptionBox.self))
            _ = __kk_buffered_writer_write_range(writer, data, 4, 1, &thrown)
            #expect(thrown == 0)
            #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == expected + [0x0042])
        }
    }

    private final class FailingWriteTarget: RuntimeJavaWriter, RuntimeOutputStreamSink {
        let failure: any Error
        var writes = 0
        var flushes = 0

        init(_ failure: any Error) { self.failure = failure }
        func write(_ text: String) throws { writes += 1; throw failure }
        func write(_ data: Data) throws { writes += 1; throw failure }
        func flush() throws { flushes += 1; throw failure }
        func close() {}
        func closeThrowing() throws {}
    }

    @Test(arguments: [0, 1, 2])
    func writeAndFlushRetainLegacyAndCheckedErrorMapping(mode: Int) throws {
        let original = runtimeAllocateIllegalStateException(message: "original callback")
        let error: any Error = switch mode {
        case 0: RuntimeKotlinThrownError(thrownRaw: original)
        case 1: RuntimeThrownHandle(original)
        default: NSError(domain: "Fixture", code: 9, userInfo: [NSLocalizedDescriptionKey: "native failure"])
        }
        let text = runtimeMakeStringRaw("A")
        let data = chars([65])
        func verify(_ thrown: Int, checked: Bool = false) throws {
            if mode == 0 || (mode == 1 && checked) {
                #expect(thrown == original)
            } else {
                #expect(thrown != original)
                let failure = try #require(runtimeThrowableBox(from: thrown))
                #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIOExceptionBox.self))
                #expect(failure.message == error.localizedDescription)
            }
        }
        for operation in 0..<4 {
            let upstream = FailingWriteTarget(error)
            let writer = runtimeRegisterJavaWriter(RuntimeBufferedWriterBox(writer: upstream, bufferSize: 1),
                fqName: "java.io.BufferedWriter", parentFQName: "java.io.Writer")
            var thrown = -1
            switch operation {
            case 0: _ = __kk_buffered_writer_new_line(writer, &thrown)
            case 1: _ = __kk_buffered_writer_flush(writer, &thrown)
            case 2: _ = __kk_buffered_writer_write(writer, text, &thrown)
            default: _ = __kk_buffered_writer_write_range(writer, data, 0, 1, &thrown)
            }
            try verify(thrown, checked: operation >= 2)
            #expect(upstream.writes == (operation == 1 ? 0 : 1))
            #expect(upstream.flushes == (operation == 1 ? 1 : 0))
        }
        for operation in 0..<3 {
            let sink = FailingWriteTarget(error)
            let stream = registerRuntimeObject(RuntimeOutputStreamBox(sink: sink))
            var thrown = -1
            switch operation {
            case 0: _ = __kk_output_stream_write_byte(stream, 65, &thrown)
            case 1: _ = __kk_output_stream_write_bytes(stream, runtimeMakeArrayRaw([65]), &thrown)
            default: _ = __kk_output_stream_flush(stream, &thrown)
            }
            try verify(thrown)
            #expect(sink.writes == (operation == 2 ? 0 : 1))
            #expect(sink.flushes == (operation == 2 ? 1 : 0))
        }
    }

    private final class RetryWriter: RuntimeJavaWriter {
        var writes = 0
        var values: [String] = []

        func write(_ text: String) throws {
            writes += 1
            if writes == 1 {
                throw RuntimeKotlinThrownError(thrownRaw: runtimeAllocateIOException(message: "first write"))
            }
            values.append(text)
        }
        func flush() throws {}
        func closeThrowing() throws {}
    }

    @Test
    func emptyRangeDoesNotRetryPreviouslyFailedPendingBuffer() throws {
        let upstream = RetryWriter()
        let handle = runtimeRegisterJavaWriter(RuntimeBufferedWriterBox(writer: upstream, bufferSize: 1),
            fqName: "java.io.BufferedWriter", parentFQName: "java.io.Writer")
        let data = chars([0x0041])
        var thrown = -1
        _ = __kk_buffered_writer_write_range(handle, data, 0, 1, &thrown)
        let failure = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIOExceptionBox.self))
        #expect(upstream.writes == 1)
        #expect(upstream.values.isEmpty)
        _ = __kk_buffered_writer_write_range(handle, data, 1, 0, &thrown)
        #expect(thrown == 0)
        #expect(upstream.writes == 1)
        _ = __kk_buffered_writer_flush(handle, &thrown)
        #expect(thrown == 0)
        #expect(upstream.writes == 2)
        #expect(upstream.values == ["A"])
        _ = __kk_buffered_writer_close_throwing(handle, &thrown)
        #expect(thrown == 0)
    }
}
#endif
