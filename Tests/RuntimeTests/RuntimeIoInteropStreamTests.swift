import Foundation
@testable import Runtime
import Testing

private let ioReadThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let state = runtimeArrayBox(from: raw) else { return -1 }
    state[0] += 1
    thrown?.pointee = state[1]
    return 255
}
private let ioRangeThunk: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, bytes, offset, count, thrown in
    guard let state = runtimeArrayBox(from: raw) else { return -1 }
    state[0] += 1
    state[2] = bytes
    state[3] = offset
    state[4] = count
    thrown?.pointee = state[1]
    if state[1] == 0, let data = runtimeArrayBox(from: bytes), count > 0, offset >= 0, offset < data.count {
        data[offset] = -1
    }
    return 1
}
private let ioObserveBytesThunk: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, bytes, thrown in
    thrown?.pointee = 0
    runtimeArrayBox(from: raw)?[2] = bytes
    return 0
}
private let ioObserveRangeThunk: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, bytes, offset, count, thrown in
    thrown?.pointee = 0
    guard let state = runtimeArrayBox(from: raw) else { return 0 }
    state[2] = bytes
    state[3] = offset
    state[4] = count
    return 0
}
private let ioFiniteRangeThunk: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, bytes, offset, count, thrown in
    thrown?.pointee = 0
    guard let state = runtimeArrayBox(from: raw), let destination = runtimeArrayBox(from: bytes) else { return -1 }
    let remaining = state.count - 1 - state[0]
    if remaining == 0 { return -1 }
    let copied = min(remaining, count)
    for index in 0..<copied { destination[offset + index] = state[1 + state[0] + index] }
    state[0] += copied
    return copied
}
/// Records the `bytes` handle a `(ByteArray, Int, Int)` read callback receives
/// and reports EOF. Kotlin callback entries cast that argument to ByteArray,
/// so callers must hand over a nominally tagged array (KUU-4298).
private let ioRecordRangeBytesThunk: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, bytes, offset, count, thrown in
    thrown?.pointee = 0
    if let state = runtimeArrayBox(from: raw) {
        state[0] += 1
        state[2] = bytes
        state[3] = offset
        state[4] = count
    }
    return -1
}
private let ioByteArrayWholeArrayBridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { environment, arguments, mask, thrown in
    thrown?.pointee = 0
    if let state = runtimeArrayBox(from: environment) { state[0] += 1; state[1] = mask }
    return kk_list_get(arguments, 0, nil)
}
private let ioAvailableThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let state = runtimeArrayBox(from: raw) else { return 0 }
    thrown?.pointee = state[1]
    return 7
}
private let ioCloseThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let state = runtimeArrayBox(from: raw) else { return 0 }
    state[5] += 1
    thrown?.pointee = state[1]
    return 0
}
private let ioDescriptionThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    let state = runtimeArrayBox(from: raw)
    thrown?.pointee = state?[1] ?? 0
    return runtimeMakeStringRaw("callback-\(state?[0] ?? 0)")
}
private let ioNoopThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in 0 }

private final class BufferedOutputRecordingSink: RuntimeOutputStreamSink {
    var log: [String] = []
    var flushFailure = 0
    var closeFailure = 0

    func write(_ data: Data) throws {
        log.append("write:" + data.map(String.init).joined(separator: ","))
    }
    func flush() throws {
        log.append("flush")
        if flushFailure != 0 { throw RuntimeKotlinThrownError(thrownRaw: flushFailure) }
    }
    func close() { try? closeThrowing() }
    func closeThrowing() throws {
        log.append("close")
        if closeFailure != 0 { throw RuntimeKotlinThrownError(thrownRaw: closeFailure) }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeIoInteropStreamTests {
    private func array(_ values: [Int]) -> Int { runtimeMakeArrayRaw(values) }
    private func values(_ raw: Int) throws -> [Int] {
        let box = try #require(runtimeArrayBox(from: raw))
        return (0..<box.count).map { box[$0] }
    }
    private func encoded(_ value: String, tag: Int) -> Int {
        var length = 0
        var byteCount = 0
        var hash = 0
        let data = runtimeRegisterFlatString(value, outLength: &length, outByteCount: &byteCount, outHash: &hash)
        return __kk_string_toByteArray_charset_flat(data.map { UnsafePointer($0) }, length, byteCount, hash, tag)
    }
    private func input(_ state: Int) -> Int {
        __kk_kotlin_source_input_stream(unsafeBitCast(ioReadThunk, to: Int.self), state,
            unsafeBitCast(ioRangeThunk, to: Int.self), state,
            unsafeBitCast(ioAvailableThunk, to: Int.self), state,
            unsafeBitCast(ioCloseThunk, to: Int.self), state,
            unsafeBitCast(ioDescriptionThunk, to: Int.self), state)
    }
    private func output(_ state: Int) -> Int {
        __kk_kotlin_sink_output_stream_range(unsafeBitCast(ioRangeThunk, to: Int.self), state,
            unsafeBitCast(ioNoopThunk, to: Int.self), state,
            unsafeBitCast(ioCloseThunk, to: Int.self), state,
            unsafeBitCast(ioDescriptionThunk, to: Int.self), state)
    }

    @Test func closeableRegistrationKeepsDistinctReaderWriterSlotsAndSharedStreamSlot() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let source = input(stateRaw)
        let sink = output(stateRaw)
        let reader = __kk_input_stream_reader_new(source)
        let writer = __kk_string_writer_new_default()
        let interfaces = [
            "kotlin.AutoCloseable", "kotlin.io.Closeable", "java.io.Closeable", "java.lang.AutoCloseable",
        ].map { runtimeStableNominalTypeID(fqName: $0) }

        for (raw, base, distinct) in [
            (source, "java.io.InputStream", false), (sink, "java.io.OutputStream", false),
            (reader, "java.io.Reader", true), (writer, "java.io.Writer", true),
        ] {
            let baseID = runtimeStableNominalTypeID(fqName: base)
            let nominalID = try #require(runtimeObjectTypeID(rawValue: raw))
            let (parents, interfaceSlots) = runtimeStorage.withMetadataLock { state in
                (state.typeParents, state.objectInterfaceSlots[UInt(bitPattern: raw)] ?? [:])
            }
            #expect((nominalID != baseID) == distinct)
            if distinct {
                #expect(parents[nominalID]?.contains(baseID) == true)
            } else {
                #expect(parents[baseID]?.contains(baseID) == false)
            }
            #expect(Set(interfaces).isSubset(of: parents[baseID] ?? []))
            #expect(interfaceSlots == Dictionary(uniqueKeysWithValues: interfaces.enumerated().map {
                ($0.element, distinct ? $0.offset : 0)
            }))
            let entries = interfaces.map { kk_itable_lookup_dynamic(raw, Int($0), 0) }
            #expect(entries.allSatisfy { $0 != 0 })
            #expect(Set(entries).count == 1)
        }
    }

    @Test func outputCallbacksReceiveTypedByteArrays() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let range = __kk_kotlin_sink_output_stream_range(
            unsafeBitCast(ioObserveRangeThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw)
        let whole = __kk_kotlin_sink_output_stream(
            unsafeBitCast(ioObserveBytesThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw)
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.ByteArray")
        let token = Int(RuntimeTypeTokenEncoding.nominalBase
            | ((typeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift))
        var thrown = 0
        for stream in [range, whole] {
            _ = __kk_output_stream_write_byte(stream, 255, &thrown)
            #expect(thrown == 0)
            #expect(kk_op_is(state[2], token) == 1)
            #expect(try values(state[2]) == [-1])
        }
        let original = array([10, 20, 30])
        _ = __kk_output_stream_write_range(range, original, 1, 2, &thrown)
        #expect(thrown == 0 && state[2] == original && state[3] == 1 && state[4] == 2)
    }

    @Test func sourceCallbacksRemainLazyAndPreserveRangesAndThrowableIdentity() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let stream = input(stateRaw)
        #expect(state[0] == 0)
        var thrown = 0
        #expect(__kk_input_stream_read(stream, &thrown) == 255 && thrown == 0)
        let destination = array([11, 22, 33])
        #expect(__kk_input_stream_read_range(stream, destination, 1, 1, &thrown) == 1)
        #expect(state[2] == destination && state[3] == 1 && state[4] == 1)
        #expect(try values(destination) == [11, -1, 33])
        #expect(__kk_input_stream_available_throwing(stream, &thrown) == 7)
        let failure = runtimeAllocateIOException(message: "original source failure")
        state[1] = failure
        _ = __kk_input_stream_read_range(stream, destination, -1, 1, &thrown)
        #expect(thrown == failure, "The Kotlin closed check must run before native range validation")
        _ = __kk_input_stream_available_throwing(stream, &thrown)
        #expect(thrown == failure)
        let closeAddress = kk_itable_lookup_dynamic(stream, Int(runtimeStableNominalTypeID(fqName: "kotlin.AutoCloseable")), 0)
        try #require(closeAddress != 0)
        let close = unsafeBitCast(closeAddress, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        _ = close(stream, &thrown)
        #expect(state[5] == 1 && thrown == failure)
        #expect(runtimeKotlinInputStream(from: stream)?.childRefs.contains(stateRaw) == true)
    }

    @Test func sinkCallbacksSeeTheOriginalArrayAndErrorsBeforeBounds() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let stream = output(stateRaw)
        let original = array([1, 2, 3])
        var thrown = 0
        _ = __kk_output_stream_write_range(stream, original, 1, 1, &thrown)
        #expect(thrown == 0 && state[2] == original && state[3] == 1 && state[4] == 1)
        let failure = runtimeAllocateIOException(message: "original sink failure")
        state[1] = failure
        _ = __kk_output_stream_write_range(stream, original, -1, 1, &thrown)
        #expect(thrown == failure && state[3] == -1)
        _ = __kk_output_stream_close_throwing(stream, &thrown)
        #expect(thrown == failure && state[5] == 1)
        let object = try #require(UnsafeMutableRawPointer(bitPattern: stream))
        #expect(tryCast(object, to: RuntimeOutputStreamBox.self)?.childRefs.contains(stateRaw) == true)
    }

    @Test func byteArrayInputRangeKeepsOverlapAndZeroLengthEOFContract() throws {
        var thrown = 0
        let backing = array([1, 2, 3, 4])
        let stream = __kk_bytearrayinputstream_new(backing, &thrown)
        #expect(thrown == 0)
        #expect(__kk_input_stream_read_range(stream, backing, 0, 0, &thrown) == 0)
        #expect(__kk_input_stream_read_range(stream, backing, 1, 3, &thrown) == 3)
        #expect(try values(backing) == [1, 1, 2, 3])
        #expect(__kk_input_stream_read(stream, &thrown) == 3)
        #expect(__kk_input_stream_read_range(stream, backing, 0, 0, &thrown) == -1)
        #expect(__kk_input_stream_read_range(stream, backing, -1, 0, &thrown) == -1)
        let message = runtimeTestStringValue(__kk_throwable_message(thrown))
        #expect(message == "Range [-1, -1 + 0) out of bounds for length 4")
    }

    @Test func byteArrayInputFactorySharesBackingAndKeepsIndependentCursors() throws {
        let backing = array([1, 2, 3])
        let bytes = try #require(runtimeArrayBox(from: backing))
        var thrown = 0
        let first = __kk_bytearray_inputStream(backing, &thrown)
        try #require(first != 0 && thrown == 0)
        let second = __kk_bytearray_inputStream(backing, &thrown)
        try #require(second != 0 && thrown == 0 && second != first)
        #expect(runtimeObjectTypeID(rawValue: first) == runtimeStableNominalTypeID(fqName: "java.io.ByteArrayInputStream"))
        bytes[0] = 9
        #expect(__kk_input_stream_read(first, &thrown) == 9 && thrown == 0)
        #expect(__kk_input_stream_read(second, &thrown) == 9 && thrown == 0)
        _ = __kk_input_stream_mark(first, 1)
        #expect(__kk_input_stream_read(first, &thrown) == 2 && thrown == 0)
        _ = __kk_input_stream_reset(first, &thrown)
        #expect(thrown == 0)
        bytes[1] = 8
        #expect(__kk_input_stream_read(first, &thrown) == 8 && thrown == 0)
        _ = __kk_input_stream_close_throwing(first, &thrown)
        #expect(thrown == 0)
        #expect(__kk_input_stream_read(first, &thrown) == 3 && thrown == 0)
        #expect(__kk_input_stream_read(first, &thrown) == -1 && thrown == 0)
        let empty = __kk_bytearray_inputStream(array([]), &thrown)
        #expect(__kk_input_stream_available_throwing(empty, &thrown) == 0 && thrown == 0)
        #expect(__kk_input_stream_read(empty, &thrown) == -1 && thrown == 0)
        // Preserve the separate existing checked range path, not JDK clamping.
        let range = __kk_bytearray_inputStream_range(backing, 1, 2, &thrown)
        #expect(__kk_input_stream_read(range, &thrown) == 8 && thrown == 0)
        #expect(__kk_input_stream_read(range, &thrown) == 3 && thrown == 0)
        #expect(__kk_input_stream_read(range, &thrown) == -1 && thrown == 0)
        #expect(__kk_bytearray_inputStream_range(backing, 1, 99, &thrown) == 0 && thrown != 0)
    }

    @Test func memoryInputSharesItsArrayAndOutputSnapshotsRemainIsolated() throws {
        let original = array([1, 2, 3])
        let source = try #require(runtimeArrayBox(from: original))
        var thrown = 0
        let stream = __kk_bytearrayinputstream_new(original, &thrown)
        #expect(thrown == 0)
        source[0] = 9
        #expect(__kk_input_stream_read(stream, &thrown) == 9)
        let object = try #require(UnsafeMutableRawPointer(bitPattern: stream))
        let memory = try #require(tryCast(object, to: RuntimeInputStreamBox.self))
        #expect(memory.markSupported())
        memory.mark()
        #expect(memory.readByte() == 2 && memory.reset())
        source[1] = 8
        #expect(memory.readByte() == 8)
        memory.close()
        #expect(memory.readByte() == 3 && memory.reset() && memory.readByte() == 8)
        #expect(memory.childRefs == [original])
        let sink = __kk_bytearray_output_stream_new(0, &thrown)
        _ = __kk_output_stream_write_range(sink, original, 1, 2, &thrown)
        let snapshot = __kk_bytearray_output_stream_to_byte_array(sink)
        let copy = try #require(runtimeArrayBox(from: snapshot))
        copy[0] = 99
        #expect(try values(__kk_bytearray_output_stream_to_byte_array(sink)) == [8, 3])
        _ = __kk_output_stream_close_throwing(sink, &thrown)
        _ = __kk_output_stream_write_byte(sink, 255, &thrown)
        #expect(try values(__kk_bytearray_output_stream_to_byte_array(sink)) == [8, 3, -1])
        _ = __kk_output_stream_write_range(sink, original, -1, 1, &thrown)
        #expect(thrown != 0 && __kk_bytearray_output_stream_size(sink) == 3)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Range [-1, -1 + 1) out of bounds for length 3")
        thrown = 0
        #expect(__kk_bytearray_output_stream_new(-1, &thrown) == 0 && thrown != 0)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Negative initial size: -1")
    }

    @Test func explicitCharsetsFollowObservedJDKEmptySurrogateAndMalformedGrouping() throws {
        // Expected bytes/code units are pinned to the distinct JVM reference
        // fixtures, not derived by calling the implementation under test.
        for tag in [0, 1, 2, 3, 4, 5] {
            #expect(try values(encoded("", tag: tag)) == [])
        }
        let isolated = runtimeKotlinStringFromUTF16CodeUnits([0xd800])
        #expect(try values(encoded(isolated, tag: 0)) == [63])
        #expect(try values(encoded(isolated, tag: 4)) == [-1, -3])
        let pair = runtimeKotlinStringFromUTF16CodeUnits([0xd800, 0xdc00])
        #expect(try values(encoded(pair, tag: 1)) == [63])
        let controls: [([Int], [UInt16])] = [
            ([-64, -81], [65533, 65533]), ([-19, -96, -128], [65533]),
            ([-30, -126], [65533]), ([-30, 65], [65533, 65]),
        ]
        for (bytes, expected) in controls {
            let decoded = __kk_bytearray_decodeToString_charset(array(bytes), 0)
            #expect(runtimeStringUTF16CodeUnits(decoded) == expected)
        }
    }

    @Test func bufferedOutputStreamDefersAndBypassesWrites() throws {
        var thrown = 0
        let sink = __kk_bytearray_output_stream_new_default()
        for size in [0, -1] {
            #expect(__kk_output_stream_buffered_sized(sink, size, &thrown) == 0)
            #expect(thrown != 0)
        }
        let stream = __kk_output_stream_buffered_sized(sink, 3, &thrown)
        #expect(thrown == 0 && stream != sink)
        #expect(__kk_output_stream_buffered_sized(stream, 0, &thrown) == stream && thrown == 0)
        #expect(__kk_output_stream_buffered(stream) == stream)
        let box = try #require(runtimeOutputStreamBox(from: stream))
        #expect(box.childRefs == [sink])
        for byte in [1, 2, 3] {
            _ = __kk_output_stream_write_byte(stream, byte, &thrown)
            #expect(thrown == 0 && __kk_bytearray_output_stream_size(sink) == 0)
        }
        _ = __kk_output_stream_write_byte(stream, 4, &thrown)
        #expect(thrown == 0 && __kk_bytearray_output_stream_size(sink) == 3)
        _ = __kk_output_stream_flush(stream, &thrown)
        #expect(thrown == 0)
        #expect(try values(__kk_bytearray_output_stream_to_byte_array(sink)) == [1, 2, 3, 4])
        _ = __kk_output_stream_write_bytes(stream, array([5, 6, 7, 8]), &thrown)
        #expect(thrown == 0)
        #expect(try values(__kk_bytearray_output_stream_to_byte_array(sink)) == [1, 2, 3, 4, 5, 6, 7, 8])
        _ = __kk_output_stream_write_byte(stream, 9, &thrown)
        _ = __kk_output_stream_close_throwing(stream, &thrown)
        #expect(thrown == 0)
        #expect(try values(__kk_bytearray_output_stream_to_byte_array(sink)) == Array(1...9))
        let single = __kk_output_stream_buffered_sized(sink, 1, &thrown)
        _ = __kk_output_stream_write_byte(single, 10, &thrown)
        #expect(__kk_bytearray_output_stream_size(sink) == 9)
        _ = __kk_output_stream_write_bytes(single, array([11]), &thrown)
        #expect(thrown == 0 && __kk_bytearray_output_stream_size(sink) == 11)
    }

    @Test func bufferedOutputStreamPreservesBulkCallbackAndCloseErrors() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let downstream = __kk_kotlin_sink_output_stream_range(
            unsafeBitCast(ioObserveRangeThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioCloseThunk, to: Int.self), stateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw)
        var thrown = 0
        let stream = __kk_output_stream_buffered_sized(downstream, 2, &thrown)
        let bytes = array([1, 2, 3, 4])
        _ = __kk_output_stream_write_range(stream, bytes, 1, 3, &thrown)
        #expect(thrown == 0 && state[2] == bytes && state[3] == 1 && state[4] == 3)
        _ = __kk_output_stream_write_range(stream, bytes, 3, 2, &thrown)
        #expect(thrown != 0)
        let closeFailure = runtimeAllocateIOException(message: "close failure")
        state[1] = closeFailure
        _ = __kk_output_stream_write_byte(stream, 9, &thrown)
        _ = __kk_output_stream_close_throwing(stream, &thrown)
        #expect(thrown == closeFailure && state[5] == 1)
        _ = __kk_output_stream_close_throwing(stream, &thrown)
        #expect(thrown == 0 && state[5] == 1)

        let recording = BufferedOutputRecordingSink()
        let original = runtimeRegisterIoStream(RuntimeOutputStreamBox(sink: recording), fqName: "java.io.OutputStream", input: false)
        let wrapper = __kk_output_stream_buffered(original)
        let flushFailure = runtimeAllocateIOException(message: "flush failure")
        recording.flushFailure = flushFailure
        recording.closeFailure = closeFailure
        _ = __kk_output_stream_write_byte(wrapper, 4, &thrown)
        #expect(recording.log.isEmpty)
        _ = __kk_output_stream_close_throwing(wrapper, &thrown)
        #expect(thrown == closeFailure)
        #expect(recording.log == ["write:4", "flush", "close"])
        #expect(try values(__kk_throwable_suppressedRaw(closeFailure)) == [flushFailure])
    }

    @Test func charsetWriterWrapsMemoryAndCallbackStreamsAndKeepsCloseFailureIdentity() throws {
        var thrown = 0
        let sink = __kk_bytearray_output_stream_new_default()
        let writer = __kk_output_stream_bufferedWriter(sink, 1)
        _ = __kk_buffered_writer_write(writer, runtimeMakeStringRaw("é"), &thrown)
        #expect(thrown == 0 && __kk_bytearray_output_stream_size(sink) == 0)
        _ = __kk_buffered_writer_flush(writer, &thrown)
        #expect(try values(__kk_bytearray_output_stream_to_byte_array(sink)) == [-23])
        _ = __kk_buffered_writer_close_throwing(writer, &thrown)
        _ = __kk_buffered_writer_write(writer, runtimeMakeStringRaw("x"), &thrown)
        #expect(thrown != 0 && __kk_bytearray_output_stream_size(sink) == 1)
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let callbackWriter = __kk_output_stream_bufferedWriter(output(stateRaw), 4)
        let failure = runtimeAllocateIOException(message: "writer close callback failure")
        state[1] = failure
        _ = __kk_buffered_writer_close_throwing(callbackWriter, &thrown)
        #expect(thrown == failure && state[5] == 1)
    }
    @Test func lazyDescriptionsKeepDynamicStateAndTypedInterpolationFailureIdentity() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let source = input(stateRaw)
        let sink = output(stateRaw)
        var thrown = 0
        #expect(runtimeStringFromRaw(__kk_io_stream_to_string(source, &thrown)) == "callback-0" && thrown == 0)
        state[0] = 7
        #expect(runtimeStringFromRaw(__kk_io_stream_to_string(source, &thrown)) == "callback-7")
        #expect(runtimeStringFromRaw(__kk_io_stream_to_string(sink, &thrown)) == "callback-7")
        #expect(extractString(from: kk_any_to_string(source, 1)) == "callback-7")
        let failure = runtimeAllocateIOException(message: "original description")
        state[1] = failure
        _ = __kk_io_stream_to_string(source, &thrown)
        #expect(thrown == failure)
        _ = __kk_io_stream_to_string(sink, &thrown)
        #expect(thrown == failure)
        _ = __kk_any_to_string_throwing(source, 1, &thrown)
        #expect(thrown == failure, "Object interpolation must preserve the original exception")
    }

    @Test func readerReadTextPropagatesInputCallbackFailureWithoutClosing() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let source = input(stateRaw)
        let reader = __kk_input_stream_reader_new(source)
        let failure = runtimeAllocateIOException(message: "original reader input failure")
        state[1] = failure
        var thrown = 0
        #expect(__kk_reader_readText(reader, &thrown) == 0)
        #expect(thrown == failure && state[0] == 1 && state[5] == 0)
    }

    @Test func sequenceInputStreamAcceptsCallbackHandlesAndClosesBoth() throws {
        let stateRaw = array([0, 0, 0, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let callback = input(stateRaw)
        var thrown = 0
        let secondStateRaw = array([0, 0, 0, 0, 0, 0])
        let secondState = try #require(runtimeArrayBox(from: secondStateRaw))
        let second = input(secondStateRaw)
        let sequence = __kk_sequence_input_stream_new(callback, second)
        #expect(state[0] == 0, "Construction must not read either stream")
        #expect(__kk_sequence_input_stream_read(sequence, &thrown) == 255 && state[0] == 1)
        #expect(__kk_sequence_input_stream_available_throwing(sequence, &thrown) == 7)
        let failure = runtimeAllocateIOException(message: "sequence original read failure")
        state[1] = failure
        _ = __kk_input_stream_read(sequence, &thrown)
        #expect(thrown == failure)
        let zero = array([])
        _ = __kk_input_stream_read_range(sequence, zero, -1, 0, &thrown)
        #expect(thrown != 0 && thrown != failure, "Sequence validates range before closed Source callback")
        _ = __kk_sequence_input_stream_close_throwing(sequence, &thrown)
        #expect(thrown == failure && state[5] == 1)
        #expect(secondState[5] == 1, "The second Source must close even when the first close throws")
        state[1] = 0
        #expect(__kk_sequence_input_stream_read(sequence, &thrown) == -1)
        #expect(__kk_input_stream_read_range(sequence, zero, -1, 0, &thrown) == -1 && thrown == 0)
        let empty = __kk_sequence_input_stream_new(__kk_bytearrayinputstream_new(zero, &thrown), __kk_bytearrayinputstream_new(zero, &thrown))
        #expect(__kk_input_stream_read_range(empty, zero, 0, 0, &thrown) == 0 && thrown == 0)
        let first = __kk_bytearrayinputstream_new(array([1, 2]), &thrown)
        let tailStream = __kk_bytearrayinputstream_new(array([3]), &thrown)
        let chain = __kk_sequence_input_stream_new(first, tailStream)
        let destination = array([9, 9, 9])
        #expect(__kk_input_stream_read_range(chain, destination, 1, 2, &thrown) == 2)
        #expect(try values(destination) == [9, 1, 2])
        let nested = __kk_sequence_input_stream_new(chain, __kk_bytearrayinputstream_new(array([4]), &thrown))
        let remaining = __kk_input_stream_readAllBytes(nested, &thrown)
        #expect(try values(remaining) == [3, 4])
        #expect(thrown == 0)
        let copyChain = __kk_sequence_input_stream_new(
            __kk_bytearrayinputstream_new(array([1, 2]), &thrown),
            __kk_bytearrayinputstream_new(array([3]), &thrown))
        #expect(kk_unbox_bool(__kk_input_stream_mark_supported(copyChain)) == 0)
        let copied = __kk_bytearray_output_stream_new_default()
        #expect(kk_unbox_long(__kk_input_stream_copyTo(copyChain, copied, kk_box_int(1), &thrown)) == 3)
        let copiedBytes = try values(__kk_bytearray_output_stream_to_byte_array(copied))
        #expect(thrown == 0 && copiedBytes == [1, 2, 3])
        state[1] = failure
        let errorChain = __kk_sequence_input_stream_new(__kk_bytearrayinputstream_new(array([7]), &thrown), input(stateRaw))
        let partial = __kk_bytearray_output_stream_new_default()
        #expect(kk_unbox_long(__kk_input_stream_copyTo(errorChain, partial, kk_box_int(1), &thrown)) == 1)
        let partialBytes = try values(__kk_bytearray_output_stream_to_byte_array(partial))
        #expect(thrown == failure && partialBytes == [7])
    }

    @Test
    func markAndSupportQueriesPreserveCheckedResetBehavior() {
        var thrown = 0
        let first = __kk_bytearrayinputstream_new(array([1, 2]), &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(__kk_input_stream_mark_supported(first)) == 1)
        #expect(__kk_input_stream_mark(first, 2) == 0)
        #expect(__kk_input_stream_read(first, &thrown) == 1 && thrown == 0)
        _ = __kk_input_stream_reset(first, &thrown)
        #expect(thrown == 0)
        #expect(__kk_input_stream_read(first, &thrown) == 1 && thrown == 0)

        let second = __kk_bytearrayinputstream_new(array([3]), &thrown)
        let sequence = __kk_sequence_input_stream_new(first, second)
        #expect(kk_unbox_bool(__kk_input_stream_mark_supported(sequence)) == 0)
        #expect(__kk_input_stream_mark(sequence, 2) == 0)
        _ = __kk_input_stream_reset(sequence, &thrown)
        #expect(thrown != 0)
    }

    @Test(arguments: [
        ([Int](), 0),
        ([-1, 0, 7], 1),
    ])
    func nativeReadBytesIsAWholePrimitiveByteArrayForTypedReflection(expected: [Int], split: Int) throws {
        var thrown = 0
        let memory = __kk_bytearrayinputstream_new(array(expected), &thrown)
        let state = array([0] + expected)
        let callback = __kk_kotlin_source_input_stream(
            unsafeBitCast(ioReadThunk, to: Int.self), state,
            unsafeBitCast(ioFiniteRangeThunk, to: Int.self), state,
            unsafeBitCast(ioNoopThunk, to: Int.self), state,
            unsafeBitCast(ioNoopThunk, to: Int.self), state,
            unsafeBitCast(ioDescriptionThunk, to: Int.self), state)
        let sequence = __kk_sequence_input_stream_new(
            __kk_bytearrayinputstream_new(array(Array(expected.prefix(split))), &thrown),
            __kk_bytearrayinputstream_new(array(Array(expected.dropFirst(split))), &thrown))
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.ByteArray")
        let token = Int(RuntimeTypeTokenEncoding.nominalBase
            | ((typeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift))
        for stream in [memory, callback, sequence] {
            let result = __kk_input_stream_readAllBytes(stream, &thrown)
            let producedBytes = try values(result)
            #expect(thrown == 0 && producedBytes == expected)
            #expect(kk_op_is(result, token) == 1, "A declared ByteArray producer must pass the real nominal check")
            let parameter = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("values"),
                runtimeMakeStringRaw("kotlin.ByteArray"), 2, 2, token)
            let function = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 1))
            let callable = kk_callable_ref_tag_kfunction(function, runtimeMakeStringRaw("bytes"),
                runtimeMakeStringRaw("kotlin.ByteArray"), 1, 0)
            let observed = array([0, 0])
            _ = __kk_kcallable_register(callable, unsafeBitCast(ioByteArrayWholeArrayBridge, to: Int.self), observed,
                registerRuntimeObject(RuntimeListBox(elements: [parameter])), registerRuntimeObject(RuntimeListBox(elements: [])),
                1, 0, 0, registerRuntimeObject(RuntimeListBox(elements: [])))
            let legacyList = registerRuntimeObject(RuntimeListBox(elements: expected))
            #expect(kk_op_is(legacyList, token) == 0, "List storage cannot impersonate a primitive ByteArray")
            let invalidMap = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [legacyList]))
            #expect(__kk_kcallable_call_by(callable, invalidMap, &thrown) == runtimeNullSentinelInt)
            let exception = try #require(runtimeThrowableBox(from: thrown))
            #expect(exception.exceptionHierarchyFQNames.contains("kotlin.IllegalArgumentException"))
            #expect(try values(observed) == [0, 0], "An incompatible whole-array argument must not reach the invoker")
            thrown = 0
            let map = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [result]))
            let returned = __kk_kcallable_call_by(callable, map, &thrown)
            #expect(thrown == 0 && returned == result, "The real typed invoker preserves the whole produced array identity")
            #expect(try values(observed) == [1, 0])
            #expect(try values(returned) == expected)
        }
    }

    @Test func runtimeScratchReadBuffersCarryByteArrayTagForKotlinCallbacks() throws {
        // KUU-4298: `__kk_input_stream_copyTo` and the KotlinInputStream branch
        // of `__kk_input_stream_readAllBytes` build a scratch RuntimeArrayBox
        // and pass it through `__kk_input_stream_read_range` into the Kotlin
        // `(ByteArray, Int, Int) -> Int` read callback, whose entry casts the
        // argument to ByteArray. An untagged buffer fails that cast with
        // ClassCastException; the nominal tag is the contract.
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.ByteArray")
        let token = Int(RuntimeTypeTokenEncoding.nominalBase
            | ((typeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift))
        func recordingStream(_ stateRaw: Int) -> Int {
            __kk_kotlin_source_input_stream(
                unsafeBitCast(ioReadThunk, to: Int.self), stateRaw,
                unsafeBitCast(ioRecordRangeBytesThunk, to: Int.self), stateRaw,
                unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw,
                unsafeBitCast(ioNoopThunk, to: Int.self), stateRaw,
                unsafeBitCast(ioDescriptionThunk, to: Int.self), stateRaw)
        }
        var thrown = 0

        let readAllStateRaw = array([0, 0, 0, 0, 0, 0])
        let readAllState = try #require(runtimeArrayBox(from: readAllStateRaw))
        _ = __kk_input_stream_readAllBytes(recordingStream(readAllStateRaw), &thrown)
        #expect(thrown == 0 && readAllState[0] == 1)
        #expect(kk_op_is(readAllState[2], token) == 1,
                "readAllBytes must hand the Kotlin read callback a kotlin.ByteArray")
        #expect(readAllState[3] == 0 && readAllState[4] == 8192)

        let copyStateRaw = array([0, 0, 0, 0, 0, 0])
        let copyState = try #require(runtimeArrayBox(from: copyStateRaw))
        let sink = __kk_kotlin_sink_output_stream_range(
            unsafeBitCast(ioNoopThunk, to: Int.self), copyStateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), copyStateRaw,
            unsafeBitCast(ioNoopThunk, to: Int.self), copyStateRaw,
            unsafeBitCast(ioDescriptionThunk, to: Int.self), copyStateRaw)
        #expect(kk_unbox_long(__kk_input_stream_copyTo(recordingStream(copyStateRaw), sink, kk_box_int(1), &thrown)) == 0)
        #expect(thrown == 0 && copyState[0] == 1)
        #expect(kk_op_is(copyState[2], token) == 1,
                "copyTo must hand the Kotlin read callback a kotlin.ByteArray")
        #expect(copyState[3] == 0 && copyState[4] == 1)

        // The same scratch buffer also reaches Kotlin callbacks through a
        // SequenceInputStream's per-child readRange delegation (KUU-4298).
        let firstStateRaw = array([0, 0, 0, 0, 0, 0])
        let firstState = try #require(runtimeArrayBox(from: firstStateRaw))
        let secondStateRaw = array([0, 0, 0, 0, 0, 0])
        let secondState = try #require(runtimeArrayBox(from: secondStateRaw))
        let sequence = __kk_sequence_input_stream_new(
            recordingStream(firstStateRaw), recordingStream(secondStateRaw))
        #expect(kk_unbox_long(__kk_input_stream_copyTo(sequence, sink, kk_box_int(1), &thrown)) == 0)
        #expect(thrown == 0)
        #expect(firstState[0] == 1 && secondState[0] == 1)
        #expect(firstState[2] == secondState[2], "SequenceInputStream forwards one scratch buffer to each child")
        #expect(kk_op_is(firstState[2], token) == 1 && kk_op_is(secondState[2], token) == 1,
                "SequenceInputStream children must receive a kotlin.ByteArray scratch buffer")
    }

    @Test func nativeFileChannelWritesActualBytesAndKeepsDescriptorAndRangeFailures() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var completed = false
        defer { if completed { try? FileManager.default.removeItem(at: directory) }
                else { print("Retained KUU1762 Runtime file proof: " + directory.path) } }
        let file = directory.appendingPathComponent("channel")
        let path = runtimeMakeStringRaw(file.path)
        var thrown = 0
        _ = __kk_native_nio_create_file(path, &thrown)
        try #require(thrown == 0)
        let writer = __kk_native_filechannel_open(path, 2, &thrown)
        try #require(writer >= 0 && thrown == 0)
        defer { var ignored = 0; _ = __kk_io_fs_close(writer, &ignored) }
        let bytes = array([9, 100, 101, -1, 9])
        #expect(__kk_native_filechannel_write(writer, bytes, 1, 3, &thrown) == 3 && thrown == 0)
        #expect(try Data(contentsOf: file) == Data([100, 101, 255]))
        #expect(__kk_native_filechannel_write(writer, bytes, -1, 1, &thrown) == 0 && thrown != 0)
        thrown = 0
        let reader = __kk_native_filechannel_open(path, 1, &thrown)
        try #require(reader >= 0 && thrown == 0)
        defer { var ignored = 0; _ = __kk_io_fs_close(reader, &ignored) }
        let destination = array([9, 9, 9, 9, 9])
        #expect(__kk_io_fs_read(reader, destination, 1, 3, &thrown) == 3 && thrown == 0)
        #expect(try values(destination) == [9, 100, 101, -1, 9])
        #expect(__kk_io_fs_read(reader, destination, 0, 1, &thrown) == 0 && thrown == 0)
        _ = __kk_native_nio_create_file(path, &thrown)
        #expect(thrown != 0)
        completed = true
    }

}
