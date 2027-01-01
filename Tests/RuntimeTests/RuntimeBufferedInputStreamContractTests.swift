import Foundation
import RuntimeABI
@testable import Runtime
import Testing

// State: next byte index, single reads, range reads, last requested length,
// closes, injected read failure, injected close failure, last array handle,
// total bytes, short-read flag, injected available error, last offset.
private let bufferedInputProbeRead: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let state = runtimeArrayBox(from: raw) else { return -1 }
    state[1] += 1
    thrown?.pointee = state[5]
    if state[5] != 0 || state[0] >= state[8] { return -1 }
    let value = 65 + state[0]
    state[0] += 1
    return value
}
private let bufferedInputProbeRange: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, bytes, offset, count, thrown in
    guard let state = runtimeArrayBox(from: raw), let target = runtimeArrayBox(from: bytes) else { return -1 }
    state[2] += 1
    state[3] = count
    state[11] = offset
    if state[14] != 0 {
        state[7] = 0
        kk_gc_collect()
        state[13] = runtimeStorage.withGCLock {
            $0.objectPointers.contains(UInt(bitPattern: bytes)) ? 1 : 0
        }
        if state[13] == 0 { return -1 }
    }
    state[7] = bytes
    thrown?.pointee = state[5]
    if state[5] != 0 || state[0] >= state[8] { return -1 }
    guard offset >= 0, count >= 0, offset <= target.count - count else { return -1 }
    let length = min(state[9] == 0 ? count : min(1, count), state[8] - state[0])
    for index in 0..<length { target[offset + index] = 65 + state[0] + index }
    state[0] += length
    if state[12] != 0 {
        var closeFailure = 0
        _ = __kk_input_stream_close_throwing(state[12], &closeFailure)
        kk_gc_collect()
        state[13] = runtimeStorage.withGCLock {
            $0.objectPointers.contains(UInt(bitPattern: bytes)) ? 1 : 0
        }
        thrown?.pointee = closeFailure
    }
    return length
}
private let bufferedInputProbeAvailable: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let state = runtimeArrayBox(from: raw) else { return 0 }
    thrown?.pointee = state[10]
    return state[9] == 0 ? state[8] - state[0] : 0
}
private let bufferedInputProbeClose: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let state = runtimeArrayBox(from: raw) else { return 0 }
    state[4] += 1
    thrown?.pointee = state[6]
    return 0
}
private let bufferedInputProbeDescription: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, thrown in
    thrown?.pointee = 0
    return runtimeMakeStringRaw("buffered-input-probe")
}

private let bufferedInputConcurrentFailure: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    _, _, _, _, thrown in
    kk_gc_collect()
    thrown?.pointee = Thread.current.threadDictionary["bufferedInputExpectedFailure"] as? Int ?? 0
    return -1
}

private final class BufferedInputBlockingCloseState: RuntimeChildReferenceProviding, @unchecked Sendable {
    let readEntered = DispatchSemaphore(value: 0)
    let sourceClosed = DispatchSemaphore(value: 0)
    let readDone = DispatchSemaphore(value: 0)
    let closeDone = DispatchSemaphore(value: 0)
    let readFailure: Int
    let closeFailure: Int
    private let lock = NSLock()
    private var closes = 0
    private var ranges = 0
    private var requestedRange = (offset: -1, count: -1)
    private var timedOut = false
    private var rooted = false
    private var readResult: (Int, Int)?
    private var closeResult: Int?
    private var upstreamRaw = 0

    init(readFailure: Int, closeFailure: Int) {
        self.readFailure = readFailure
        self.closeFailure = closeFailure
    }

    var childRefs: [Int] { [readFailure, closeFailure].filter { $0 != 0 } }

    func setUpstream(_ raw: Int) { lock.withLock { upstreamRaw = raw } }
    func upstream() -> Int { lock.withLock { upstreamRaw } }

    func recordRange(offset: Int, count: Int) {
        lock.withLock {
            ranges += 1
            requestedRange = (offset, count)
        }
        readEntered.signal()
    }

    func recordClose() {
        lock.withLock { closes += 1 }
        sourceClosed.signal()
    }

    func recordWait(timedOut: Bool, rooted: Bool) {
        lock.withLock { self.timedOut = timedOut; self.rooted = rooted }
    }

    func recordRead(_ result: Int, _ thrown: Int) {
        lock.withLock { readResult = (result, thrown) }
        readDone.signal()
    }

    func recordCloseResult(_ thrown: Int) {
        lock.withLock { closeResult = thrown }
        closeDone.signal()
    }

    func verify() {
        let snapshot = lock.withLock { (closes, ranges, requestedRange, timedOut, rooted, readResult, closeResult) }
        #expect(snapshot.0 == 1 && snapshot.1 == 1)
        #expect(snapshot.2.offset == 0 && snapshot.2.count == 2)
        #expect(!snapshot.3 && snapshot.4)
        #expect(snapshot.5?.0 == -1 && snapshot.5?.1 == readFailure)
        #expect(snapshot.6 == closeFailure)
    }
}

private func bufferedInputBlockingCloseState(_ raw: Int) -> BufferedInputBlockingCloseState? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: BufferedInputBlockingCloseState.self)
}

private func bufferedInputWait(_ semaphore: DispatchSemaphore, seconds: Double) -> Bool {
    let blocking = runtimeGCSafepoints.beginBlockingIfEnrolled()
    defer { if blocking { runtimeGCSafepoints.endBlocking() } }
    return semaphore.wait(timeout: .now() + seconds) == .success
}

private let bufferedInputBlockingRange: @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, bytes, offset, count, thrown in
    guard let state = bufferedInputBlockingCloseState(raw) else { return -1 }
    state.recordRange(offset: offset, count: count)
    let released = bufferedInputWait(state.sourceClosed, seconds: 3)
    // The concurrent closer can return before this callback completes; both
    // the upstream and scratch handles must remain traced during collection.
    if released { kk_gc_collect() }
    let upstream = state.upstream()
    let rooted = runtimeStorage.withGCLock {
        $0.objectPointers.contains(UInt(bitPattern: bytes)) && $0.objectPointers.contains(UInt(bitPattern: upstream))
    }
    state.recordWait(timedOut: !released, rooted: rooted)
    thrown?.pointee = state.readFailure
    return -1
}

private let bufferedInputBlockingClose: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let state = bufferedInputBlockingCloseState(raw) else { return 0 }
    state.recordClose()
    thrown?.pointee = state.closeFailure
    return 0
}

private let bufferedInputUnusedCallback: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, thrown in
    thrown?.pointee = 0
    return 0
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeBufferedInputStreamContractTests {
    private func source(count: Int = 4, short: Bool = false) throws -> (Int, RuntimeArrayBox) {
        let raw = runtimeMakeArrayRaw([0, 0, 0, -1, 0, 0, 0, 0, count, short ? 1 : 0, 0, -1, 0, 0, 0])
        let state = try #require(runtimeArrayBox(from: raw))
        let stream = __kk_kotlin_source_input_stream(
            unsafeBitCast(bufferedInputProbeRead, to: Int.self), raw,
            unsafeBitCast(bufferedInputProbeRange, to: Int.self), raw,
            unsafeBitCast(bufferedInputProbeAvailable, to: Int.self), raw,
            unsafeBitCast(bufferedInputProbeClose, to: Int.self), raw,
            unsafeBitCast(bufferedInputProbeDescription, to: Int.self), raw
        )
        return (stream, state)
    }

    @Test func wrapperIsDistinctLazyAndUsesExistingInputSlots() throws {
        let (source, state) = try source()
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        #expect(buffered != source)
        #expect(runtimeObjectTypeID(rawValue: buffered)
            == runtimeStableNominalTypeID(fqName: "java.io.BufferedInputStream"))
        #expect(state[0] == 0 && state[1] == 0 && state[2] == 0)
        #expect(__kk_input_stream_buffered(buffered, 0, &thrown) == buffered && thrown == 0)
        #expect(__kk_input_stream_buffered_default(buffered, &thrown) == buffered && thrown == 0)

        let readEntry = kk_vtable_lookup(buffered, RuntimeInputStreamVTableSlot.read.rawValue)
        try #require(readEntry != 0)
        let read = unsafeBitCast(readEntry, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        #expect(read(buffered, &thrown) == 65 && thrown == 0)
        #expect(state[0] == 2 && state[1] == 0 && state[2] == 1 && state[3] == 2)
        #expect(__kk_input_stream_available_throwing(buffered, &thrown) == 3 && thrown == 0)
        #expect(read(buffered, &thrown) == 66 && thrown == 0)
        #expect(state[0] == 2 && state[2] == 1)
        #expect(__kk_input_stream_available_throwing(buffered, &thrown) == 2 && thrown == 0)
        let closeEntry = kk_itable_lookup_dynamic(buffered, Int(runtimeStableNominalTypeID(fqName: "java.io.Closeable")), 0)
        try #require(closeEntry != 0)
        let close = unsafeBitCast(closeEntry, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        #expect(close(buffered, &thrown) == 0 && thrown == 0)
        #expect(__kk_input_stream_close_throwing(buffered, &thrown) == 0 && thrown == 0)
        #expect(state[4] == 1)
        #expect(read(buffered, &thrown) == -1 && thrown != 0)
    }

    @Test func markResetAndSkipWithinBufferedBytesDoNotReissueCallbacks() throws {
        let (source, state) = try source()
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        #expect(kk_unbox_bool(__kk_input_stream_mark_supported(buffered)) == 1)
        _ = __kk_input_stream_reset(buffered, &thrown)
        #expect(thrown != 0)
        _ = __kk_input_stream_mark(buffered, 2)
        #expect(__kk_input_stream_read(buffered, &thrown) == 65 && thrown == 0)
        #expect(__kk_input_stream_read(buffered, &thrown) == 66 && thrown == 0)
        #expect(state[0] == 2 && state[2] == 1)
        _ = __kk_input_stream_reset(buffered, &thrown)
        #expect(thrown == 0)
        #expect(__kk_input_stream_read(buffered, &thrown) == 65 && thrown == 0)
        #expect(state[0] == 2 && state[2] == 1)
        #expect(__kk_input_stream_skip(buffered, 1, &thrown) == 1 && thrown == 0)
        #expect(state[0] == 2 && state[2] == 1)
        #expect(__kk_input_stream_read(buffered, &thrown) == 67 && thrown == 0)
        #expect(state[0] == 4 && state[2] == 2)
    }

    @Test func checkedFillAndClosePreserveExactThrownHandles() throws {
        let (source, state) = try source()
        var thrown = 0
        #expect(__kk_input_stream_buffered(source, 0, &thrown) == 0 && thrown != 0)
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let readFailure = runtimeAllocateIOException(message: "original input read failure")
        state[5] = readFailure
        #expect(__kk_input_stream_read(buffered, &thrown) == -1 && thrown == readFailure)
        #expect(state[0] == 0 && state[2] == 1)
        state[5] = 0
        #expect(__kk_input_stream_read(buffered, &thrown) == 65 && thrown == 0)
        let closeFailure = runtimeAllocateIOException(message: "original input close failure")
        state[6] = closeFailure
        _ = __kk_input_stream_close_throwing(buffered, &thrown)
        #expect(thrown == closeFailure && state[4] == 1)
        _ = __kk_input_stream_close_throwing(buffered, &thrown)
        #expect(thrown == 0 && state[4] == 1)
    }

    @Test(arguments: [false, true])
    func bypassPassesOriginalRangeAndPermitsShortReads(short: Bool) throws {
        let (source, state) = try source(count: 6, short: short)
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let destination = runtimeMakeArrayRaw([0, 0, 0, 0, 0, 0])
        let array = try #require(runtimeArrayBox(from: destination))
        let copied = __kk_input_stream_read_range(buffered, destination, 1, 4, &thrown)
        #expect(thrown == 0)
        #expect(copied == (short ? 1 : 4))
        #expect(state[7] == destination && state[11] == 1 && state[3] == 4)
        #expect(state[2] == 1)
        let expected: [Int] = short ? [0, 65, 0, 0, 0, 0] : [0, 65, 66, 67, 68, 0]
        #expect(array.elements == expected)
    }

    @Test func markGrowthKeepsReplayUntilInvalidationAndRootsNewScratch() throws {
        let (source, state) = try source(count: 6)
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let wrapper = try #require(runtimeBufferedInputStreamBox(from: buffered))
        let pin = kk_pin_object(buffered)
        defer { _ = kk_unpin_object(pin) }
        _ = __kk_input_stream_mark(buffered, 4)
        #expect(__kk_input_stream_read(buffered, &thrown) == 65 && thrown == 0)
        let initialScratch = state[7]
        #expect(__kk_input_stream_read(buffered, &thrown) == 66 && thrown == 0)
        #expect(__kk_input_stream_read(buffered, &thrown) == 67 && thrown == 0)
        let grownScratch = state[7]
        #expect(grownScratch != initialScratch && state[11] == 2 && state[3] == 2)
        #expect(wrapper.childRefs.contains(source) && wrapper.childRefs.contains(grownScratch))
        #expect(runtimeArrayHasType(rawValue: grownScratch, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray")))
        kk_gc_collect()
        let live = runtimeStorage.withGCLock {
            $0.objectPointers.contains(UInt(bitPattern: source)) && $0.objectPointers.contains(UInt(bitPattern: grownScratch))
        }
        try #require(live)
        #expect(__kk_input_stream_read(buffered, &thrown) == 68 && thrown == 0)
        #expect(state[2] == 2)
        _ = __kk_input_stream_reset(buffered, &thrown)
        #expect(thrown == 0)
        for expected in 65...68 { #expect(__kk_input_stream_read(buffered, &thrown) == expected && thrown == 0) }
        #expect(state[2] == 2)
        #expect(__kk_input_stream_read(buffered, &thrown) == 69 && thrown == 0)
        #expect(state[2] == 3 && state[3] == 4)
        _ = __kk_input_stream_reset(buffered, &thrown)
        #expect(thrown != 0)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Resetting to invalid mark")
    }

    @Test func compactMarkedPrefixWithoutLosingReplayOrIncreasingCapacity() throws {
        let (source, state) = try source(count: 6)
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 4, &thrown)
        try #require(buffered != 0 && thrown == 0)
        #expect(__kk_input_stream_read(buffered, &thrown) == 65 && thrown == 0)
        let originalScratch = state[7]
        _ = __kk_input_stream_mark(buffered, 3)
        for expected in 66...69 { #expect(__kk_input_stream_read(buffered, &thrown) == expected && thrown == 0) }
        #expect(state[2] == 2 && state[3] == 1 && state[7] == originalScratch)
        _ = __kk_input_stream_reset(buffered, &thrown)
        #expect(thrown == 0)
        for expected in 66...69 { #expect(__kk_input_stream_read(buffered, &thrown) == expected && thrown == 0) }
        #expect(state[2] == 2)
        #expect(__kk_input_stream_read(buffered, &thrown) == 70 && thrown == 0)
        #expect(state[2] == 3 && state[3] == 4)
        _ = __kk_input_stream_reset(buffered, &thrown)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Resetting to invalid mark")
    }

    @Test func readerAdapterKeepsCheckedBufferedSourceThrowable() throws {
        let (source, state) = try source()
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let reader = __kk_input_stream_reader_new(buffered)
        let failure = runtimeAllocateIOException(message: "original buffered Reader input error")
        state[5] = failure
        #expect(__kk_reader_readText(reader, &thrown) == 0 && thrown == failure)
        #expect(state[2] == 1 && state[4] == 0)
    }

    @Test func availableErrorAndClosedPrecedenceRemainChecked() throws {
        let (source, state) = try source()
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let failure = runtimeAllocateIOException(message: "original available failure")
        state[10] = failure
        _ = __kk_input_stream_available_throwing(buffered, &thrown)
        #expect(thrown == failure)
        state[10] = 0
        _ = __kk_input_stream_close_throwing(buffered, &thrown)
        #expect(thrown == 0)
        let byte = runtimeMakeArrayRaw([0])
        _ = __kk_input_stream_read_range(buffered, byte, -1, 1, &thrown)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Stream closed")
        _ = __kk_input_stream_read_range(buffered, byte, 0, 0, &thrown)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Stream closed")
        _ = __kk_input_stream_skip(buffered, 0, &thrown)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Stream closed")
        _ = __kk_input_stream_available_throwing(buffered, &thrown)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Stream closed")
    }

    @Test func memoryAndSequenceKeepActualReadAllBytesAndAliasing() throws {
        let backing = runtimeMakeArrayRaw([1, 2, 3])
        let bytes = try #require(runtimeArrayBox(from: backing))
        var thrown = 0
        let memory = __kk_bytearrayinputstream_new(backing, &thrown)
        let buffered = __kk_input_stream_buffered(memory, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        bytes[0] = 9
        #expect(__kk_input_stream_read(buffered, &thrown) == 9 && thrown == 0)
        bytes[1] = 8
        // Once filled, BufferedInputStream keeps its own buffered byte.
        #expect(__kk_input_stream_read(buffered, &thrown) == 2 && thrown == 0)
        let tail = __kk_input_stream_readAllBytes(buffered, &thrown)
        #expect(thrown == 0)
        let expectedTail: [Int] = [3]
        #expect(runtimeArrayBox(from: tail)?.elements == expectedTail)
        let other = __kk_bytearrayinputstream_new(runtimeMakeArrayRaw([4, 5]), &thrown)
        let last = __kk_bytearrayinputstream_new(runtimeMakeArrayRaw([6, 7]), &thrown)
        let sequence = __kk_sequence_input_stream_new(other, last)
        let wrapped = __kk_input_stream_buffered(sequence, 2, &thrown)
        try #require(wrapped != 0 && thrown == 0)
        let data = __kk_input_stream_readAllBytes(wrapped, &thrown)
        #expect(thrown == 0)
        let expectedData: [Int] = [4, 5, 6, 7]
        #expect(runtimeArrayBox(from: data)?.elements == expectedData)
    }

    @Test(arguments: [1, 4], [false, true])
    func reentrantCloseDuringReadKeepsCallbackRootsAndDoesNotReadAgain(count: Int, short: Bool) throws {
        let (source, state) = try source(count: 6, short: short)
        var thrown = 0
        let buffered = __kk_input_stream_buffered(source, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let wrapper = try #require(runtimeBufferedInputStreamBox(from: buffered))
        let wrapperPin = kk_pin_object(buffered)
        defer { _ = kk_unpin_object(wrapperPin) }
        state[12] = buffered
        let bytes = runtimeMakeArrayRaw(Array(repeating: 0, count: count))
        let array = try #require(runtimeArrayBox(from: bytes))
        let bytesPin = kk_pin_object(bytes)
        defer { _ = kk_unpin_object(bytesPin) }
        let copied = __kk_input_stream_read_range(buffered, bytes, 0, count, &thrown)
        if count == 4 && !short {
            #expect(copied == 4 && thrown == 0)
            #expect(array.elements == [65, 66, 67, 68])
        } else {
            #expect(copied == -1)
            #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Stream closed")
            #expect(array.elements == (count == 1 ? [0] : [65, 0, 0, 0]))
        }
        #expect(state[2] == 1 && state[4] == 1 && state[13] == 1)
        #expect(wrapper.childRefs.isEmpty)
    }

    @Test func concurrentCheckedReadsDoNotExchangeThrowableHandlesOrBlockGC() throws {
        let failures = (0..<8).map { runtimeAllocateIOException(message: "failure \($0)") }
        let pins = failures.map(kk_pin_object)
        defer { for pin in pins { _ = kk_unpin_object(pin) } }
        let raw = runtimeMakeArrayRaw(Array(repeating: 0, count: 15))
        let upstream = __kk_kotlin_source_input_stream(
            unsafeBitCast(bufferedInputProbeRead, to: Int.self), raw,
            unsafeBitCast(bufferedInputConcurrentFailure, to: Int.self), raw,
            unsafeBitCast(bufferedInputProbeAvailable, to: Int.self), raw,
            unsafeBitCast(bufferedInputProbeClose, to: Int.self), raw,
            unsafeBitCast(bufferedInputProbeDescription, to: Int.self), raw
        )
        var thrown = 0
        let buffered = __kk_input_stream_buffered(upstream, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let pin = kk_pin_object(buffered)
        defer { _ = kk_unpin_object(pin) }
        DispatchQueue.concurrentPerform(iterations: failures.count) { index in
            __kk_gc_mutator_enter()
            defer { __kk_gc_mutator_leave() }
            Thread.current.threadDictionary["bufferedInputExpectedFailure"] = failures[index]
            defer { Thread.current.threadDictionary.removeObject(forKey: "bufferedInputExpectedFailure") }
            var error = 0
            #expect(__kk_input_stream_read(buffered, &error) == -1 && error == failures[index])
        }
    }

    @Test(arguments: [false, true])
    func concurrentCloseUnblocksUpstreamReadAndPreservesBothExceptions(closeFails: Bool) throws {
        let state = BufferedInputBlockingCloseState(
            readFailure: runtimeAllocateIOException(message: "source closed"),
            closeFailure: closeFails ? runtimeAllocateIOException(message: "close failure") : 0
        )
        let raw = registerRuntimeObject(state)
        let statePin = kk_pin_object(raw)
        var workersJoined = true
        defer { if workersJoined { _ = kk_unpin_object(statePin) } }
        let upstream = __kk_kotlin_source_input_stream(
            unsafeBitCast(bufferedInputUnusedCallback, to: Int.self), raw,
            unsafeBitCast(bufferedInputBlockingRange, to: Int.self), raw,
            unsafeBitCast(bufferedInputUnusedCallback, to: Int.self), raw,
            unsafeBitCast(bufferedInputBlockingClose, to: Int.self), raw,
            unsafeBitCast(bufferedInputUnusedCallback, to: Int.self), raw
        )
        state.setUpstream(upstream)
        var thrown = 0
        let buffered = __kk_input_stream_buffered(upstream, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        let wrapper = try #require(runtimeBufferedInputStreamBox(from: buffered))
        let pin = kk_pin_object(buffered)
        defer { if workersJoined { _ = kk_unpin_object(pin) } }

        workersJoined = false
        DispatchQueue.global().async {
            __kk_gc_mutator_enter()
            var error = 0
            let result = __kk_input_stream_read(buffered, &error)
            __kk_gc_mutator_leave()
            state.recordRead(result, error)
        }
        let readEntered = bufferedInputWait(state.readEntered, seconds: 2)
        DispatchQueue.global().async {
            __kk_gc_mutator_enter()
            var error = 0
            _ = __kk_input_stream_close_throwing(buffered, &error)
            __kk_gc_mutator_leave()
            state.recordCloseResult(error)
        }
        let promptlyClosed = bufferedInputWait(state.closeDone, seconds: 1)
        let readReturned = bufferedInputWait(state.readDone, seconds: 4)
        // Always allow the old implementation's bounded callback to return
        // before releasing the pins, so baseline failure cannot leak a worker.
        let closeReturned = promptlyClosed || bufferedInputWait(state.closeDone, seconds: 2)
        // Preserve the original timing observations, but always attempt to
        // unblock and join both workers before disposing their fixture roots.
        if !readReturned || !closeReturned { state.sourceClosed.signal() }
        let readJoined = readReturned || bufferedInputWait(state.readDone, seconds: 2)
        let closeJoined = closeReturned || bufferedInputWait(state.closeDone, seconds: 2)
        workersJoined = readJoined && closeJoined
        // If a worker is irrecoverably stuck, retain the roots rather than
        // allowing collection while that worker can still access them.
        try #require(workersJoined)
        try #require(readReturned && closeReturned)
        #expect(readEntered && promptlyClosed)
        state.verify()
        #expect(wrapper.childRefs.isEmpty)
        _ = __kk_input_stream_close_throwing(buffered, &thrown)
        #expect(thrown == 0)
        state.verify()
    }

    @Test func directBypassPreservesOverlappingByteArrayBacking() throws {
        let raw = runtimeMakeArrayRaw([1, 2, 3, 4])
        let bytes = try #require(runtimeArrayBox(from: raw))
        var thrown = 0
        let memory = __kk_bytearrayinputstream_new(raw, &thrown)
        let buffered = __kk_input_stream_buffered(memory, 2, &thrown)
        try #require(buffered != 0 && thrown == 0)
        #expect(__kk_input_stream_read_range(buffered, raw, 1, 2, &thrown) == 2 && thrown == 0)
        #expect(bytes.elements == [1, 1, 2, 4])
        #expect(__kk_input_stream_read(buffered, &thrown) == 2 && thrown == 0)
        #expect(__kk_input_stream_read(buffered, &thrown) == 4 && thrown == 0)
        #expect(__kk_input_stream_read(buffered, &thrown) == -1 && thrown == 0)
    }

    @Test(arguments: [false, true])
    func readAllBytesRootsScratchAcrossCallbackCollection(buffered: Bool) throws {
        let (source, state) = try source()
        var thrown = 0
        let stream = buffered ? __kk_input_stream_buffered(source, 2, &thrown) : source
        try #require(stream != 0 && thrown == 0)
        let pin = kk_pin_object(stream)
        defer { _ = kk_unpin_object(pin) }
        state[14] = 1
        let bytes = __kk_input_stream_readAllBytes(stream, &thrown)
        #expect(thrown == 0)
        #expect(state[13] == 1)
        #expect(runtimeArrayBox(from: bytes)?.elements == [65, 66, 67, 68])
    }

}
