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
}
