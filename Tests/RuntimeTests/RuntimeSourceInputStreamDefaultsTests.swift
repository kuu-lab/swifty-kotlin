@testable import Runtime
import Testing

private let sourceInputRead: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let box = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return -1 }
    let reads = box[0]
    box[0] = reads + 1
    if reads == box[1] {
        thrown?.pointee = box[2]
        return -1
    }
    thrown?.pointee = 0
    return reads < box[4] ? 65 + reads : -1
}

private let sourceInputRangeOverride: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, bytes, offset, count, thrown in
    guard let box = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return -1 }
    box[3] += 1
    // Generated Kotlin's explicit super.read(buffer, offset, count) targets
    // the base bridge directly, not this virtual override again.
    return __kk_input_stream_read_range(raw, bytes, offset, count, thrown)
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeSourceInputStreamDefaultsTests {
    private func makeSource(overridesRange: Bool) throws -> (Int, RuntimeObjectBox) {
        let root = Int(runtimeStableNominalTypeID(fqName: "java.io.InputStream"))
        let parent = Int(runtimeStableNominalTypeID(fqName: "fixtures.SourceInputParent"))
        let child = Int(runtimeStableNominalTypeID(fqName: "fixtures.SourceInputChild"))
        _ = kk_type_register_super(parent, root)
        _ = kk_type_register_super(child, parent)
        let raw = kk_object_new(5, child)
        let box = try #require(resolveRuntimeHandle(raw, as: RuntimeObjectBox.self))
        box[1] = -1
        box[4] = 3
        _ = kk_object_register_vtable_method(raw, RuntimeIoStreamVTableSlot.inputRead, unsafeBitCast(sourceInputRead, to: Int.self))
        let inherited: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
            __kk_input_stream_read_range($0, $1, $2, $3, $4)
        }
        _ = kk_object_register_vtable_method(raw, RuntimeIoStreamVTableSlot.inputReadRange,
            unsafeBitCast(overridesRange ? sourceInputRangeOverride : inherited, to: Int.self))
        return (raw, box)
    }

    @Test(arguments: [false, true])
    func inheritedDefaultAndOverrideWithExplicitSuperDoNotReenterRange(overridesRange: Bool) throws {
        let (raw, box) = try makeSource(overridesRange: overridesRange)
        let bytes = runtimeMakeArrayRaw([0, 0])
        var thrown = 0
        #expect(__kk_input_stream_read_bytes(raw, bytes, &thrown) == 2 && thrown == 0)
        #expect(runtimeArrayBox(from: bytes)?.elements == [65, 66])
        #expect(box[3] == (overridesRange ? 1 : 0))
        #expect(__kk_input_stream_read_range(raw, bytes, 1, 1, &thrown) == 1 && thrown == 0)
        #expect(runtimeArrayBox(from: bytes)?.elements == [65, 67])
        #expect(box[3] == (overridesRange ? 1 : 0))
        #expect(__kk_input_stream_available_throwing(raw, &thrown) == 0 && thrown == 0)
        #expect(__kk_input_stream_close_throwing(raw, &thrown) == 0 && thrown == 0)
        #expect(__kk_input_stream_read_range(raw, bytes, 1, 1, &thrown) == -1 && thrown == 0)
        let count = box[0]
        #expect(__kk_input_stream_read_range(raw, bytes, 2, 0, &thrown) == 0 && thrown == 0)
        #expect(__kk_input_stream_read_range(raw, bytes, 2, 1, &thrown) == -1 && thrown != 0)
        #expect(box[0] == count)
    }

    @Test(arguments: [0, 1], [false, true])
    func onlyLaterIOExceptionReturnsPrefix(failureAfter: Int, ioFailure: Bool) throws {
        let (raw, box) = try makeSource(overridesRange: false)
        let failure = ioFailure ? runtimeAllocateIOException(message: "IO")
            : runtimeAllocateIllegalStateException(message: "unchecked")
        box[1] = failureAfter
        box[2] = failure
        let bytes = runtimeMakeArrayRaw([0, 0, 0])
        var thrown = 0
        let result = __kk_input_stream_read_range(raw, bytes, 0, 3, &thrown)
        if failureAfter > 0 && ioFailure {
            #expect(result == 1 && thrown == 0)
        } else {
            #expect(result == -1 && thrown == failure)
        }
        #expect(runtimeArrayBox(from: bytes)?.elements == (failureAfter == 0 ? [0, 0, 0] : [65, 0, 0]))
        #expect(box[0] == failureAfter + 1)
    }

    @Test(arguments: [false, true])
    func delegatingStreamMarkAndSkipPreserveCallbackOrder(sequence: Bool) throws {
        let (raw, box) = try makeSource(overridesRange: true)
        let available: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, failure in
            failure?.pointee = 0
            guard let box = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return 0 }
            return max(0, box[4] - box[0])
        }
        let close: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, failure in
            failure?.pointee = 0
            return 0
        }
        let description: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, failure in
            failure?.pointee = 0
            return runtimeMakeStringRaw("fixture input")
        }
        let callback = __kk_kotlin_source_input_stream(
            unsafeBitCast(sourceInputRead, to: Int.self), raw,
            unsafeBitCast(sourceInputRangeOverride, to: Int.self), raw,
            unsafeBitCast(available, to: Int.self), raw,
            unsafeBitCast(close, to: Int.self), raw,
            unsafeBitCast(description, to: Int.self), raw)
        var thrown = -1
        let tail = __kk_bytearrayinputstream_new(runtimeMakeArrayRaw([90]), &thrown)
        let stream = sequence ? __kk_sequence_input_stream_new(callback, tail) : callback
        #expect(kk_unbox_bool(__kk_input_stream_mark_supported(stream)) == 0)
        #expect(__kk_input_stream_mark(stream, 2) == 0)
        _ = __kk_input_stream_reset(stream, &thrown)
        let resetFailure = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(resetFailure, RuntimeIOExceptionBox.self))
        #expect(box[0] == 0 && box[3] == 0)
        #expect(__kk_input_stream_skip(stream, 1, &thrown) == 1 && thrown == 0)
        #expect(box[0] == 1 && box[3] == 0)
        let failure = runtimeAllocateIOException(message: "original callback failure")
        box[1] = 1
        box[2] = failure
        #expect(__kk_input_stream_skip(stream, 4, &thrown) == 0 && thrown == failure)
        #expect(box[0] == 2 && box[3] == 0)
    }

    @Test func generatedNominalAdmissionRequiresExistingRegisteredSlots() throws {
        let (valid, _) = try makeSource(overridesRange: true)
        #expect(RuntimeSourceInputStream(raw: valid) != nil)
        let root = Int(runtimeStableNominalTypeID(fqName: "java.io.InputStream"))
        let plain = kk_object_new(5, Int(runtimeStableNominalTypeID(fqName: "fixtures.UnrelatedInput")))
        _ = kk_object_register_vtable_method(plain, RuntimeIoStreamVTableSlot.inputRead, unsafeBitCast(sourceInputRead, to: Int.self))
        _ = kk_object_register_vtable_method(plain, RuntimeIoStreamVTableSlot.inputReadRange, unsafeBitCast(sourceInputRangeOverride, to: Int.self))
        #expect(RuntimeSourceInputStream(raw: plain) == nil)
        let incompleteType = Int(runtimeStableNominalTypeID(fqName: "fixtures.IncompleteInput"))
        _ = kk_type_register_super(incompleteType, root)
        let incomplete = kk_object_new(5, incompleteType)
        #expect(RuntimeSourceInputStream(raw: incomplete) == nil)
        #expect(RuntimeSourceInputStream(raw: runtimeMakeArrayRaw([1])) == nil)
        #expect(RuntimeSourceInputStream(raw: 0) == nil)
    }
}
