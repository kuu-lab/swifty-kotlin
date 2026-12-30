@testable import Runtime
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
        _ = __kk_bytearray_output_stream_reset(stream)
        #expect(runtimeStringFromRaw(describe(stream, &thrown)) == "" && thrown == 0)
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
        let failure = runtimeAllocateIOException(message: "original description failure")
        state[1] = failure
        _ = describe(stream, &thrown)
        #expect(thrown == failure)
    }
}
