import Foundation
@testable import Runtime
import RuntimeABI
import Testing

private final class CopyProbe {
    var reads: [Int] = []
    var buffers: [Int] = []
    var writes: [[Int]] = []
    var failure = 0
    var lifecycle = 0
}

private let copyRead: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, raw, offset, length, thrown in
    guard let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
          let probe = tryCast(pointer, to: CopyProbe.self),
          let array = runtimeArrayBox(from: raw), offset == 0, length == array.count, length >= 2
    else { return -1 }
    probe.reads.append(length)
    probe.buffers.append(raw)
    if probe.reads.count > 2 {
        thrown?.pointee = probe.failure
        return -1
    }
    array[0] = probe.reads.count == 1 ? 65 : 0xD800
    array[1] = probe.reads.count == 1 ? 0 : 66
    return 2
}

private let copyWrite: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, raw, offset, length, thrown in
    guard let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
          let probe = tryCast(pointer, to: CopyProbe.self),
          let array = runtimeArrayBox(from: raw), offset == 0, length >= 0, length <= array.count
    else { return 0 }
    probe.buffers.append(raw)
    probe.writes.append(array.rawValues(in: 0 ..< length).map { Int(runtimeCharArrayUnit($0)) })
    thrown?.pointee = probe.failure
    return 0
}

private let copyLifecycle: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, _ in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let probe = tryCast(pointer, to: CopyProbe.self) { probe.lifecycle += 1 }
    return 0
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeReaderCopyRangeTests {
    enum Failure: CaseIterable, Sendable { case none, read, write }

    private func register(_ probe: CopyProbe, reader: Bool) -> Int {
        let child = runtimeStableNominalTypeID(fqName: reader ? "test.CopyReader" : "test.CopyWriter")
        let base = runtimeStableNominalTypeID(fqName: reader ? "java.io.Reader" : "java.io.Writer")
        let raw = registerRuntimeObject(probe, typeID: child)
        _ = kk_type_register_super(Int(child), Int(base))
        if reader {
            _ = kk_object_register_vtable_method(raw, RuntimeIoStreamVTableSlot.readerReadChars,
                unsafeBitCast(copyRead, to: Int.self))
        } else {
            _ = kk_object_register_vtable_method(raw, RuntimeWriterVTableSlot.writeRange.rawValue,
                unsafeBitCast(copyWrite, to: Int.self))
            for slot in [RuntimeWriterVTableSlot.flush, .close] {
                _ = kk_object_register_vtable_method(raw, slot.rawValue, unsafeBitCast(copyLifecycle, to: Int.self))
            }
        }
        return raw
    }

    @Test(arguments: Failure.allCases, [true, false])
    func virtualCopyUsesOneBufferAndStopsAtTheOriginalFailure(failure: Failure, useDefault: Bool) throws {
        let input = CopyProbe()
        let output = CopyProbe()
        let reader = register(input, reader: true)
        let writer = register(output, reader: false)
        let exception = runtimeAllocateIOException(message: "exact")
        if failure == .read { input.failure = exception }
        if failure == .write { output.failure = exception }
        var thrown = -1
        let result = useDefault
            ? __kk_reader_copyTo_default(reader, writer, &thrown)
            : __kk_reader_copyTo(reader, writer, 2, &thrown)
        let size = useDefault ? 8192 : 2
        #expect(thrown == (failure == .none ? 0 : exception))
        #expect(kk_unbox_long(result) == (failure == .write ? 2 : 4))
        #expect(input.reads == Array(repeating: size, count: failure == .write ? 1 : 3))
        #expect(output.writes == (failure == .write ? [[65, 0]] : [[65, 0], [0xD800, 66]]))
        #expect(output.lifecycle == 0)
        let buffer = try #require(input.buffers.first)
        #expect(runtimeArrayHasType(rawValue: buffer, typeID: runtimeStableNominalTypeID(fqName: "kotlin.CharArray")))
        #expect(Set(input.buffers + output.buffers) == [buffer])
    }

    @Test
    func nativeReaderCopiesUTF16UnitsAcrossSingleUnitSegmentsAndRepeatedEOF() throws {
        let bytes = RuntimeInputStreamBox(data: Data("A\0😀B".utf8))
        let reader = __kk_input_stream_reader_new(registerRuntimeObject(bytes))
        let output = CopyProbe()
        let writer = register(output, reader: false)
        var thrown = -1
        #expect(kk_unbox_long(__kk_reader_copyTo(reader, writer, 1, &thrown)) == 5)
        #expect(thrown == 0)
        #expect(kk_unbox_long(__kk_reader_copyTo_default(reader, writer, &thrown)) == 0)
        #expect(thrown == 0)
        #expect(output.writes == [[65], [0], [0xD83D], [0xDE00], [66]])
        #expect(output.lifecycle == 0)
    }

    @Test
    func interruptedSurrogatePairLeavesTheLowUnitForTheNextRead() throws {
        let bytes = RuntimeInputStreamBox(data: Data("😀B".utf8))
        let reader = __kk_input_stream_reader_new(registerRuntimeObject(bytes))
        let output = CopyProbe()
        output.failure = runtimeAllocateIOException(message: "stop")
        let writer = register(output, reader: false)
        var thrown = -1
        #expect(kk_unbox_long(__kk_reader_copyTo(reader, writer, 1, &thrown)) == 1)
        #expect(thrown == output.failure)
        #expect(output.writes == [[0xD83D]])
        let tail = __kk_reader_readText(reader, &thrown)
        #expect(thrown == 0)
        #expect(runtimeStringUTF16CodeUnits(tail) == [0xDE00, 66])
    }
}
