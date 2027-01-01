@testable import Runtime
import RuntimeABI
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
    @Test func registeredInputSlotsPreserveRealRawContracts() throws {
        var thrown = 0
        let stream = __kk_bytearrayinputstream_new(runtimeMakeArrayRaw([65, 66, 67, 68, 69, 70, 71]), &thrown)
        try #require(stream != 0 && thrown == 0)
        let methods = runtimeStorage.withMetadataLock {
            $0.objectVtableMethods[UInt(bitPattern: stream)] ?? [:]
        }
        #expect(Set(methods.keys) == Set(1...11))
        #expect(methods[4] == methods[5])
        func entry(_ slot: Int) throws -> Int {
            let method = try #require(methods[slot])
            try #require(method != 0)
            #expect(kk_vtable_lookup(stream, slot) == method)
            return method
        }
        typealias Checked = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
        typealias CheckedArg = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
        typealias Range = @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int
        let read = unsafeBitCast(try entry(1), to: Checked.self)
        let available = unsafeBitCast(try entry(2), to: Checked.self)
        let skip = unsafeBitCast(try entry(3), to: CheckedArg.self)
        let readList = unsafeBitCast(try entry(4), to: CheckedArg.self)
        let readArray = unsafeBitCast(try entry(5), to: CheckedArg.self)
        let readRange = unsafeBitCast(try entry(6), to: Range.self)
        let readAll = unsafeBitCast(try entry(7), to: Checked.self)
        let mark = unsafeBitCast(try entry(8), to: (@convention(c) (Int, Int) -> Int).self)
        let reset = unsafeBitCast(try entry(9), to: Checked.self)
        let supported = unsafeBitCast(try entry(10), to: (@convention(c) (Int) -> Int).self)
        let close = unsafeBitCast(try entry(11), to: Checked.self)

        #expect(available(stream, &thrown) == 7 && thrown == 0)
        #expect(kk_unbox_bool(supported(stream)) == 1)
        #expect(read(stream, &thrown) == 65 && thrown == 0)
        #expect(mark(stream, 0) == 0)
        #expect(skip(stream, 1, &thrown) == 1 && thrown == 0)
        #expect(reset(stream, &thrown) == 0 && thrown == 0)
        let list = RuntimeListBox(elements: [0, 0])
        let listRaw = registerRuntimeObject(list)
        #expect(readList(stream, listRaw, &thrown) == 2 && thrown == 0)
        #expect(list[0] == 66 && list[1] == 67)
        let array = runtimeMakeArrayRaw([0, 0])
        #expect(readArray(stream, array, &thrown) == 2 && thrown == 0)
        #expect(runtimeArrayBox(from: array)?.elements == [68, 69])
        #expect(readRange(stream, array, 2, 1, &thrown) == -1 && thrown != 0)
        #expect(runtimeArrayBox(from: array)?.elements == [68, 69])
        #expect(readRange(stream, array, 1, 1, &thrown) == 1 && thrown == 0)
        #expect(runtimeArrayBox(from: array)?.elements == [68, 70])
        let remainder = readAll(stream, &thrown)
        #expect(thrown == 0)
        #expect(runtimeArrayBox(from: remainder)?.elements == [71])
        #expect(read(stream, &thrown) == -1 && thrown == 0)
        #expect(close(stream, &thrown) == 0 && thrown == 0)
    }

    @Test func inputBridgeSlotsPreserveFrozenABI() throws {
        let links = [
            "__kk_input_stream_read", "__kk_input_stream_available_throwing", "__kk_input_stream_skip",
            "__kk_input_stream_read_bytes", "__kk_input_stream_read_bytes", "__kk_input_stream_read_range",
            "__kk_input_stream_readAllBytes", "__kk_input_stream_mark", "__kk_input_stream_reset",
            "__kk_input_stream_mark_supported", "__kk_input_stream_close_throwing",
        ]
        let arities = [1, 1, 2, 2, 2, 4, 1, 2, 1, 1, 1]
        let slots = RuntimeInputStreamVTableSlot.allCases
        #expect(slots.map(\.rawValue) == Array(1...11))
        #expect(slots.map(\.bridgeLinkName) == links)
        for (slot, arity) in zip(slots, arities) {
            let spec = try #require(RuntimeABISpec.byName[slot.bridgeLinkName])
            let hasOutThrown = spec.parameters.last?.type == .nullableIntptrPointer
            #expect(hasOutThrown == (slot != .mark && slot != .markSupported))
            #expect(spec.isThrowing == hasOutThrown)
            #expect(spec.parameters.count - (hasOutThrown ? 1 : 0) == arity)
        }
    }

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
        _ = kk_object_register_vtable_method(raw, RuntimeInputStreamVTableSlot.read.rawValue, unsafeBitCast(sourceInputRead, to: Int.self))
        let inherited: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
            __kk_input_stream_read_range($0, $1, $2, $3, $4)
        }
        _ = kk_object_register_vtable_method(raw, RuntimeInputStreamVTableSlot.readRange.rawValue,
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

    @Test(arguments: [false, true])
    func sourceSkipUsesBoundedVirtualRangeReads(overridesRange: Bool) throws {
        let (raw, box) = try makeSource(overridesRange: overridesRange)
        box[4] = 2051
        var thrown = 0
        #expect(__kk_input_stream_skip(raw, -1, &thrown) == 0 && thrown == 0)
        #expect(__kk_input_stream_skip(raw, 0, &thrown) == 0 && thrown == 0)
        #expect(box[0] == 0 && box[3] == 0)
        #expect(__kk_input_stream_skip(raw, 2050, &thrown) == 2050 && thrown == 0)
        #expect(box[0] == 2050 && box[3] == (overridesRange ? 2 : 0))
        #expect(__kk_input_stream_skip(raw, 10, &thrown) == 1 && thrown == 0)
        #expect(box[3] == (overridesRange ? 4 : 0))
        let failure = runtimeAllocateIOException(message: "skip failed")
        box[1] = box[0]
        box[2] = failure
        #expect(__kk_input_stream_skip(raw, 1, &thrown) == -1 && thrown == failure)
    }

    @Test func generatedNominalAdmissionRequiresExistingRegisteredSlots() throws {
        let (valid, _) = try makeSource(overridesRange: true)
        #expect(RuntimeSourceInputStream(raw: valid) != nil)
        let root = Int(runtimeStableNominalTypeID(fqName: "java.io.InputStream"))
        let plain = kk_object_new(5, Int(runtimeStableNominalTypeID(fqName: "fixtures.UnrelatedInput")))
        _ = kk_object_register_vtable_method(plain, RuntimeInputStreamVTableSlot.read.rawValue, unsafeBitCast(sourceInputRead, to: Int.self))
        _ = kk_object_register_vtable_method(plain, RuntimeInputStreamVTableSlot.readRange.rawValue, unsafeBitCast(sourceInputRangeOverride, to: Int.self))
        #expect(RuntimeSourceInputStream(raw: plain) == nil)
        let incompleteType = Int(runtimeStableNominalTypeID(fqName: "fixtures.IncompleteInput"))
        _ = kk_type_register_super(incompleteType, root)
        let incomplete = kk_object_new(5, incompleteType)
        #expect(RuntimeSourceInputStream(raw: incomplete) == nil)
        #expect(RuntimeSourceInputStream(raw: runtimeMakeArrayRaw([1])) == nil)
        #expect(RuntimeSourceInputStream(raw: 0) == nil)
    }
}
