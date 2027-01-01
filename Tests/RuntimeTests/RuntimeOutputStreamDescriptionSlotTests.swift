@testable import Runtime
import RuntimeABI
import Testing

private let streamDescriptionProbe: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    let state = runtimeArrayBox(from: raw)
    thrown?.pointee = state?[1] ?? 0
    return runtimeMakeStringRaw("callback-\(state?[0] ?? 0)")
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeOutputStreamDescriptionSlotTests {
    private func registeredDescription(_ raw: Int) throws -> @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int {
        let methods = runtimeStorage.withMetadataLock {
            $0.objectVtableMethods[UInt(bitPattern: raw)] ?? [:]
        }
        #expect(Set(methods.keys) == Set(0...6))
        let entry = try #require(methods[0])
        #expect(kk_vtable_lookup(raw, 0) == entry)
        return unsafeBitCast(entry, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
    }

    @Test func registeredSlotsPreserveRawWriteAndLifecycleContracts() throws {
        let stream = __kk_bytearray_output_stream_new_default()
        let methods = runtimeStorage.withMetadataLock {
            $0.objectVtableMethods[UInt(bitPattern: stream)] ?? [:]
        }
        #expect(Set(methods.keys) == Set(0...6))
        #expect(methods[2] == methods[3])
        func registeredEntry(_ slot: Int) throws -> Int {
            let entry = try #require(methods[slot])
            try #require(entry != 0)
            #expect(kk_vtable_lookup(stream, slot) == entry)
            return entry
        }
        typealias Write = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
        typealias RangeWrite = @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int
        typealias Lifecycle = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
        let writeByte = unsafeBitCast(try registeredEntry(1), to: Write.self)
        let writeList = unsafeBitCast(try registeredEntry(2), to: Write.self)
        let writeArray = unsafeBitCast(try registeredEntry(3), to: Write.self)
        let writeRange = unsafeBitCast(try registeredEntry(4), to: RangeWrite.self)
        let flush = unsafeBitCast(try registeredEntry(5), to: Lifecycle.self)
        let close = unsafeBitCast(try registeredEntry(6), to: Lifecycle.self)
        let list = registerRuntimeObject(RuntimeListBox(elements: [66, 67]))
        let bytes = runtimeMakeArrayRaw([68, 69])
        var thrown = 0
        _ = writeByte(stream, 65, &thrown)
        #expect(thrown == 0)
        _ = writeList(stream, list, &thrown)
        #expect(thrown == 0)
        _ = writeArray(stream, bytes, &thrown)
        #expect(thrown == 0)
        _ = writeRange(stream, bytes, 1, 1, &thrown)
        #expect(thrown == 0)
        _ = writeRange(stream, bytes, 2, 1, &thrown)
        #expect(thrown != 0)

        // A real live String object is neither a ByteArray nor a List.
        let wrongCarrier = runtimeMakeStringRaw("not a buffer")
        try #require(runtimeStringFromRaw(wrongCarrier) == "not a buffer")
        func expectUnchangedRejectedBuffer(_ message: String) throws {
            let exception = try #require(runtimeThrowableBox(from: thrown))
            #expect(exception.exceptionFQName == "kotlin.IllegalArgumentException")
            #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == message)
            let snapshot = try #require(runtimeArrayBox(from: __kk_bytearray_output_stream_to_byte_array(stream)))
            #expect((0..<snapshot.count).map { snapshot[$0] } == [65, 66, 67, 68, 69, 69])
        }
        for writeBuffer in [writeList, writeArray] {
            _ = writeBuffer(stream, wrongCarrier, &thrown)
            try expectUnchangedRejectedBuffer("expected ByteArray/List<Int> buffer")
        }
        _ = writeRange(stream, wrongCarrier, 0, 1, &thrown)
        try expectUnchangedRejectedBuffer("expected ByteArray")
        // A succeeding checked operation clears the error without adding bytes.
        _ = writeRange(stream, bytes, 0, 0, &thrown)
        #expect(thrown == 0)
        _ = flush(stream, &thrown)
        #expect(thrown == 0)
        _ = close(stream, &thrown)
        #expect(thrown == 0)
        let snapshot = try #require(runtimeArrayBox(from: __kk_bytearray_output_stream_to_byte_array(stream)))
        #expect((0..<snapshot.count).map { snapshot[$0] } == [65, 66, 67, 68, 69, 69])
    }

    @Test func byteArrayBridgeSlotsPreserveFrozenABI() throws {
        let links = [
            "__kk_bytearray_output_stream_to_string",
            "__kk_output_stream_write_byte", "__kk_output_stream_write_bytes",
            "__kk_output_stream_write_bytes", "__kk_output_stream_write_range",
            "__kk_output_stream_flush", "__kk_output_stream_close_throwing",
        ]
        let arities = [1, 2, 2, 2, 4, 1, 1]
        let slots = RuntimeOutputStreamVTableSlot.allCases
        #expect(slots.map(\.rawValue) == Array(0...6))
        #expect(slots.map(\.byteArrayBridgeLinkName) == links)
        for (slot, arity) in zip(slots, arities) {
            let spec = try #require(RuntimeABISpec.byName[slot.byteArrayBridgeLinkName])
            let hasOutThrown = spec.parameters.last?.type == .nullableIntptrPointer
            #expect(hasOutThrown == (slot != .description))
            #expect(spec.isThrowing == hasOutThrown)
            #expect(spec.parameters.count - (hasOutThrown ? 1 : 0) == arity)
        }
    }

    @Test func byteArrayOutputDescriptionUsesCurrentBytes() throws {
        var thrown = 0
        let stream = __kk_bytearray_output_stream_new_default()
        let describe = try registeredDescription(stream)
        #expect(runtimeStringFromRaw(describe(stream, &thrown)) == "" && thrown == 0)
        for value in [65, 195, 169] {
            _ = __kk_output_stream_write_byte(stream, value, &thrown)
            #expect(thrown == 0)
        }
        thrown = 123
        let description = describe(stream, &thrown)
        #expect(runtimeStringFromRaw(description) == "Aé" && thrown == 0)
        #expect(runtimeStringFromRaw(description) == runtimeStringFromRaw(__kk_bytearray_output_stream_to_string(stream)))
        let buffered = __kk_output_stream_buffered(stream)
        let describeBuffered = try registeredDescription(buffered)
        #expect(runtimeStringFromRaw(describeBuffered(buffered, &thrown))
            == runtimeStringFromRaw(__kk_io_stream_to_string(buffered, &thrown)))
        #expect(thrown == 0)
        #expect(runtimeAnyToStringOverrideRaw(buffered) == nil)
        _ = __kk_bytearray_output_stream_reset(stream)
        #expect(runtimeStringFromRaw(describe(stream, &thrown)) == "" && thrown == 0)
    }

    @Test func byteArrayDescriptionDecodesWithoutRegisteringInternalSnapshot() throws {
        let cases: [([Int], String)] = [
            ([], ""),
            ([0, 65], "\0A"),
            ([239, 187, 191, 65], "\u{FEFF}A"),
            ([237, 160, 128], "�"),
            ([226, 130, 65, 255], "�A�"),
            ([240, 159, 152, 128], "😀"),
            ([192, 175], "��"),
            ([244, 144, 128, 128], "����"),
            ([238, 160, 128], "\u{E800}"),
        ]
        for (bytes, expected) in cases {
            var thrown = 0
            let stream = __kk_bytearray_output_stream_new_default()
            let describe = try registeredDescription(stream)
            for byte in bytes {
                _ = __kk_output_stream_write_byte(stream, byte, &thrown)
                #expect(thrown == 0)
            }
            let snapshotRaw = __kk_bytearray_output_stream_to_byte_array(stream)
            let snapshot = try #require(runtimeArrayBox(from: snapshotRaw))
            let signed = bytes.map { Int(Int8(bitPattern: UInt8($0))) }
            #expect(snapshot.elements == signed)
            let expectedRaw = __kk_bytearray_decodeToString_charset(snapshotRaw, 0)
            #expect(runtimeStringFromRaw(expectedRaw) == KotlinStringSurrogateEncoding.encode(expected))

            let before = runtimeStorage.withGCLock { ($0.objectPointers.count, $0.arrayStorageByOwner.count) }
            let description = __kk_bytearray_output_stream_to_string(stream)
            let after = runtimeStorage.withGCLock { ($0.objectPointers.count, $0.arrayStorageByOwner.count) }
            #expect(after.0 == before.0 + 1)
            #expect(after.1 == before.1)
            #expect(runtimeStringFromRaw(description) == runtimeStringFromRaw(expectedRaw))
            #expect(runtimeStringFromRaw(describe(stream, &thrown)) == runtimeStringFromRaw(expectedRaw))
            #expect(thrown == 0)
            #expect(extractString(from: kk_any_member_to_string(stream)) == KotlinStringSurrogateEncoding.encode(expected))
            #expect(__kk_bytearray_output_stream_size(stream) == bytes.count)

            _ = __kk_bytearray_output_stream_reset(stream)
            _ = __kk_output_stream_write_byte(stream, 90, &thrown)
            #expect(thrown == 0)
            #expect(runtimeStringFromRaw(__kk_bytearray_output_stream_to_string(stream)) == "Z")
            #expect(snapshot.elements == signed)
        }
    }

    @Test func adapterDescriptionRetainsCallbackAndOriginalException() throws {
        let stateRaw = runtimeMakeArrayRaw([0, 0])
        let state = try #require(runtimeArrayBox(from: stateRaw))
        let stream = __kk_kotlin_sink_output_stream_range(
            0, 0, 0, 0, 0, 0,
            unsafeBitCast(streamDescriptionProbe, to: Int.self), stateRaw
        )
        let describe = try registeredDescription(stream)
        var thrown = 0
        #expect(runtimeStringFromRaw(describe(stream, &thrown)) == "callback-0" && thrown == 0)
        state[0] = 7
        #expect(runtimeStringFromRaw(describe(stream, &thrown)) == "callback-7" && thrown == 0)
        #expect(runtimeStringFromRaw(__kk_io_stream_to_string(stream, &thrown)) == "callback-7")
        #expect(extractString(from: kk_any_member_to_string(stream)) == "callback-7")
        let failure = runtimeAllocateIOException(message: "original description failure")
        state[1] = failure
        _ = describe(stream, &thrown)
        #expect(thrown == failure)
        _ = __kk_any_member_to_string_throwing(stream, &thrown)
        #expect(thrown == failure)
    }

    @Test func erasedByteArrayOutputDescriptionUsesLiveBytes() throws {
        var thrown = 0
        let stream = __kk_bytearray_output_stream_new(0, &thrown)
        #expect(thrown == 0)
        func check(_ expected: String) {
            #expect(extractString(from: kk_any_member_to_string(stream)) == expected)
            #expect(extractString(from: kk_any_to_string(stream, 1)) == expected)
            #expect(extractString(from: __kk_any_member_to_string_throwing(stream, &thrown)) == expected)
            #expect(thrown == 0)
            #expect(extractString(from: __kk_any_to_string_throwing(stream, 1, &thrown)) == expected)
            #expect(thrown == 0)
        }
        check("")
        for value in [65, 195, 169, 0, 240, 159, 152, 128, 226, 130, 65, 255] {
            _ = __kk_output_stream_write_byte(stream, value, &thrown)
            #expect(thrown == 0)
        }
        check("Aé\0😀�A�")
        _ = __kk_bytearray_output_stream_reset(stream)
        check("")
        _ = __kk_output_stream_write_byte(stream, 90, &thrown)
        check("Z")
    }
}
