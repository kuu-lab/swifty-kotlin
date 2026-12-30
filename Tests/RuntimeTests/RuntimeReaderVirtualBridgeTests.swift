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
private let readerTextCloseProbe: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    if let state = runtimeArrayBox(from: raw) { state[5] += 1 }
    thrown?.pointee = 0
    return 0
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeReaderVirtualBridgeTests {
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

}
