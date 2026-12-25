import Foundation
import RuntimeABI

protocol RuntimeReaderInputStream: AnyObject {
    func readByte() -> Int
    func available() -> Int
    func close()
}

/// Optional capability for streams whose `read(byte[], off, len)` must perform
/// a single underlying read call rather than looping byte-wise (e.g. sockets,
/// where a second blocking `recv` would hang waiting for data that never
/// arrives). Returns the chunk read, or an empty array at end-of-stream.
protocol RuntimeChunkedInputStream: RuntimeReaderInputStream {
    func readChunk(_ maxCount: Int) -> [Int]
}

protocol RuntimeReaderCharSource: AnyObject {
    /// Next character or -1 at EOF / after close. Stream-backed boxes report
    /// a decoded Unicode scalar value; Kotlin-reader sources report a UTF-16
    /// code unit (matching a Kotlin Char / `Reader.read()`).
    func read() -> Int
    /// Returns a line in the runtime's lossless UTF-16 String representation.
    func readLine() -> String?
    /// Returns the runtime's lossless UTF-16 String representation.
    func readText() throws -> String
    func ready() -> Bool
    func close()
}

final class RuntimeBufferedReaderBox: RuntimeReaderCharSource, RuntimeChildReferenceProviding {
    private var inputStream: (any RuntimeReaderInputStream)?
    private var upstreamReader: (any RuntimeReaderCharSource)?
    private var fileHandle: FileHandle?
    private var pendingData: Data
    /// Offset (from `pendingData.startIndex`) of the first unconsumed byte.
    /// `read()`/`readLine()` advance this cursor instead of removing bytes
    /// from the front of `pendingData` — each front removal would shift every
    /// remaining byte (O(buffer)), turning a full drain quadratic. Consumed
    /// bytes are dropped once per refill, so consumption is amortized O(1).
    private var readOffset: Int
    private var closed: Bool
    private var reachedEOF: Bool
    private let chunkSize: Int

    private var pendingStartIndex: Data.Index {
        pendingData.index(pendingData.startIndex, offsetBy: readOffset)
    }

    private var pendingByteCount: Int {
        pendingData.count - readOffset
    }

    init(fileHandle: FileHandle, chunkSize: Int = 4096) {
        self.fileHandle = fileHandle
        self.pendingData = Data()
        self.readOffset = 0
        self.closed = false
        self.reachedEOF = false
        self.chunkSize = max(1, chunkSize)
    }

    init(data: Data, chunkSize: Int = 4096) {
        self.fileHandle = nil
        self.pendingData = data
        self.readOffset = 0
        self.closed = false
        self.reachedEOF = true
        self.chunkSize = max(1, chunkSize)
    }

    convenience init(inputStream: any RuntimeReaderInputStream) {
        self.init(data: Data())
        self.inputStream = inputStream
        self.reachedEOF = false
    }

    convenience init(reader: any RuntimeReaderCharSource) {
        self.init(data: Data())
        self.upstreamReader = reader
    }

    var childRefs: [Int] {
        var refs = (inputStream as? RuntimeChildReferenceProviding)?.childRefs ?? []
        refs.append(contentsOf: (upstreamReader as? RuntimeChildReferenceProviding)?.childRefs ?? [])
        return refs
    }

    func readLine() -> String? {
        guard !closed else { return nil }
        if let upstreamReader { return upstreamReader.readLine() }

        while true {
            if let (lineLength, terminatorLength) = locateLineTerminator() {
                let lineStart = pendingStartIndex
                let lineEnd = pendingData.index(lineStart, offsetBy: lineLength)
                readOffset += lineLength + terminatorLength
                let line = String(decoding: pendingData[lineStart ..< lineEnd], as: UTF8.self)
                return runtimeKotlinStringFromUTF16CodeUnits(Array(line.utf16))
            }

            if reachedEOF {
                guard pendingByteCount > 0 else { return nil }
                let line = String(decoding: pendingData[pendingStartIndex...], as: UTF8.self)
                pendingData.removeAll(keepingCapacity: false)
                readOffset = 0
                return runtimeKotlinStringFromUTF16CodeUnits(Array(line.utf16))
            }

            if !readNextChunk() {
                reachedEOF = true
            }
        }
    }

    func readLines() -> [String] {
        guard !closed else { return [] }
        var remaining: [String] = []
        while let line = readLine() {
            remaining.append(line)
        }
        return remaining
    }

    /// Does NOT close the reader, matching Kotlin's `Reader.readText()`
    /// contract (callers wrap in `use` to release the underlying file handle).
    func readText() throws -> String {
        guard !closed else { throw RuntimeThrownHandle(runtimeAllocateIOException(message: "Stream closed")) }
        if let upstreamReader { return try upstreamReader.readText() }
        var data = pendingData.suffix(from: pendingStartIndex)
        pendingData.removeAll(keepingCapacity: false)
        readOffset = 0
        while !reachedEOF {
            if try !readNextChunk(checked: true) {
                reachedEOF = true
            } else {
                data.append(pendingData)
                pendingData.removeAll(keepingCapacity: false)
            }
        }
        return KotlinStringSurrogateEncoding.encode(String(decoding: data, as: UTF8.self))
    }

    func read() -> Int {
        guard !closed else { return -1 }
        if let upstreamReader { return upstreamReader.read() }

        while true {
            if pendingByteCount > 0 {
                let byte = pendingData[pendingStartIndex]
                readOffset += 1
                if byte & 0x80 == 0 {
                    return Int(byte)
                }
                var codePoint: UInt32 = 0
                let totalBytes: Int
                if byte & 0xE0 == 0xC0 {
                    totalBytes = 2
                    codePoint = UInt32(byte & 0x1F)
                } else if byte & 0xF0 == 0xE0 {
                    totalBytes = 3
                    codePoint = UInt32(byte & 0x0F)
                } else if byte & 0xF8 == 0xF0 {
                    totalBytes = 4
                    codePoint = UInt32(byte & 0x07)
                } else {
                    return Int(byte)
                }
                while pendingByteCount < totalBytes - 1 {
                    if reachedEOF { return Int(byte) }
                    if !readNextChunk() { reachedEOF = true }
                }
                if pendingByteCount < totalBytes - 1 { return Int(byte) }
                for _ in 1 ..< totalBytes {
                    let cont = pendingData[pendingStartIndex]
                    readOffset += 1
                    codePoint = (codePoint << 6) | UInt32(cont & 0x3F)
                }
                return Int(codePoint)
            }

            if reachedEOF { return -1 }
            if !readNextChunk() { reachedEOF = true }
        }
    }

    func ready() -> Bool {
        guard !closed else { return false }
        if let upstreamReader { return upstreamReader.ready() }
        if let inputStream { return pendingByteCount > 0 || inputStream.available() > 0 }
        return pendingByteCount > 0 || !reachedEOF
    }

    func close() {
        guard !closed else { return }
        inputStream?.close()
        inputStream = nil
        upstreamReader?.close()
        upstreamReader = nil
        try? fileHandle?.close()
        fileHandle = nil
        pendingData.removeAll(keepingCapacity: false)
        readOffset = 0
        closed = true
    }

    deinit {
        close()
    }

    private func readNextChunk() -> Bool {
        (try? readNextChunk(checked: false)) ?? false
    }

    private func readNextChunk(checked: Bool) throws -> Bool {
        if let inputStream {
            var chunk = Data()
            for _ in 0 ..< chunkSize {
                let byte = try checked ? readCheckedByte(inputStream) : inputStream.readByte()
                if byte < 0 { break }
                chunk.append(UInt8(truncatingIfNeeded: byte))
            }
            guard !chunk.isEmpty else { return false }
            dropConsumedPrefix()
            pendingData.append(chunk)
            return true
        }
        guard let fileHandle else { return false }
        let chunk: Data?
        do { chunk = try fileHandle.read(upToCount: chunkSize) }
        catch {
            if checked { throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription)) }
            return false
        }
        guard let chunk, !chunk.isEmpty else { return false }
        dropConsumedPrefix()
        pendingData.append(chunk)
        return true
    }

    /// readText is checked: never turn an underlying callback's thrown
    /// result into EOF. Leave the legacy readLine/read() paths unchanged.
    private func readCheckedByte(_ input: any RuntimeReaderInputStream) throws -> Int {
        var thrown = 0
        let byte: Int
        if let callback = input as? RuntimeKotlinInputStreamBox {
            byte = callback.read(&thrown)
        } else if let sequence = input as? RuntimeSequenceInputStreamBox {
            byte = sequence.readByte(&thrown)
        } else if let stream = input as? RuntimeInputStreamBox {
            byte = stream.readByte()
            runtimePropagateInputStreamError(stream, &thrown)
        } else {
            byte = input.readByte()
        }
        if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        return byte
    }

    private func dropConsumedPrefix() {
        guard readOffset > 0 else { return }
        pendingData.removeFirst(readOffset)
        readOffset = 0
    }

    private func locateLineTerminator() -> (lineLength: Int, terminatorLength: Int)? {
        let startIndex = pendingStartIndex
        var index = startIndex
        while index < pendingData.endIndex {
            let byte = pendingData[index]
            if byte == 0x0A {
                return (pendingData.distance(from: startIndex, to: index), 1)
            }
            if byte == 0x0D {
                let nextIndex = pendingData.index(after: index)
                if nextIndex < pendingData.endIndex {
                    let lineLength = pendingData.distance(from: startIndex, to: index)
                    return (lineLength, pendingData[nextIndex] == 0x0A ? 2 : 1)
                }
                if reachedEOF {
                    return (pendingData.distance(from: startIndex, to: index), 1)
                }
                return nil
            }
            index = pendingData.index(after: index)
        }
        return nil
    }
}

class RuntimeInputStreamBox: RuntimeChildReferenceProviding, RuntimeReaderInputStream {
    var readError: String? { nil }
    private let data: Data
    private let arrayRaw: Int?
    private let end: Int
    private var offset: Int
    private var markPosition: Int
    private var closed: Bool
    private let closeIsNoOp: Bool

    init(data: Data, closeIsNoOp: Bool = false) {
        self.data = data
        self.arrayRaw = nil
        self.end = data.count
        self.closeIsNoOp = closeIsNoOp
        self.offset = 0
        self.markPosition = 0
        self.closed = false
    }

    init(arrayRaw: Int, offset: Int, length: Int) {
        self.data = Data()
        self.arrayRaw = arrayRaw
        self.end = offset + length
        self.closeIsNoOp = true
        self.offset = offset
        self.markPosition = offset
        self.closed = false
    }

    var childRefs: [Int] { arrayRaw.map { [$0] } ?? [] }

    private func byte(at index: Int) -> UInt8 {
        guard let arrayRaw else { return data[index] }
        if let array = runtimeArrayBox(from: arrayRaw) { return UInt8(truncatingIfNeeded: array[index]) }
        return UInt8(truncatingIfNeeded: kk_unbox_int(runtimeListBox(from: arrayRaw)?[index] ?? 0))
    }

    func readByte() -> Int {
        guard !closed, offset < end else { return -1 }
        defer { offset += 1 }
        return Int(byte(at: offset))
    }

    // ByteArrayInputStream.read(ByteArray, offset, count) uses an overlap-safe
    // copy of the backing array and returns EOF before a zero-length read.
    var isByteArrayBacked: Bool {
        arrayRaw.flatMap { runtimeArrayBox(from: $0) } != nil
    }

    func readByteArrayRange(into destination: RuntimeArrayBox, offset destinationOffset: Int, count: Int) -> Int? {
        guard let arrayRaw, let source = runtimeArrayBox(from: arrayRaw) else { return nil }
        if available() == 0 { return -1 }
        let copied = min(count, available())
        // Match System.arraycopy for an overlapping copy without a temporary
        // buffer proportional to the requested read length.
        if source === destination, destinationOffset > offset, destinationOffset < offset + copied {
            for index in (0 ..< copied).reversed() {
                destination[destinationOffset + index] = Int(Int8(truncatingIfNeeded: source[offset + index]))
            }
        } else {
            for index in 0 ..< copied {
                destination[destinationOffset + index] = Int(Int8(truncatingIfNeeded: source[offset + index]))
            }
        }
        offset += copied
        return copied
    }

    // ByteArrayInputStream checks EOF before the zero-length read case.
    // In-memory byte-array streams are the only native streams whose close is a no-op.
    func emptyReadResult() -> Int { closeIsNoOp && offset >= end ? -1 : 0 }

    func available() -> Int { closed ? 0 : max(0, end - offset) }

    func skip(_ count: Int) -> Int {
        guard !closed else { return 0 }
        let bounded = max(0, min(count, available()))
        offset += bounded
        return bounded
    }

    func readAllBytes() -> [Int] {
        guard !closed else { return [] }
        let values = (offset..<end).map { Int(Int8(bitPattern: byte(at: $0))) }
        offset = end
        return values
    }

    func mark() {
        if closeIsNoOp { markPosition = offset }
    }
    func markSupported() -> Bool { closeIsNoOp }
    func reset() -> Bool {
        guard closeIsNoOp else { return false }
        offset = markPosition
        return true
    }
    func close() {
        if !closeIsNoOp { closed = true }
    }
}

final class RuntimeSequenceInputStreamBox: RuntimeChildReferenceProviding, RuntimeReaderInputStream {
    private var current: Int?
    private var remaining: Int?

    init(first: Int, second: Int) {
        self.current = first
        self.remaining = second
    }

    var childRefs: [Int] { [current, remaining].compactMap { $0 } }

    private func advance(_ outThrown: UnsafeMutablePointer<Int>?) -> Bool {
        if let raw = current {
            _ = __kk_input_stream_close_throwing(raw, outThrown)
            if let outThrown, outThrown.pointee != 0 { return false }
        }
        current = remaining
        remaining = nil
        return true
    }

    func readByte(_ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
        while let raw = current {
            let byte = __kk_input_stream_read(raw, outThrown)
            if let outThrown, outThrown.pointee != 0 { return -1 }
            if byte != -1 { return byte }
            if !advance(outThrown) { return -1 }
        }
        return -1
    }

    func readRange(_ bytes: Int, _ offset: Int, _ count: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
        guard current != nil else { return -1 }
        let size = runtimeArrayBox(from: bytes)?.count ?? runtimeListBox(from: bytes)?.count
        guard let size, offset >= 0, count >= 0, offset <= size - count else {
            outThrown?.pointee = runtimeAllocateIndexOutOfBoundsException(message: "SequenceInputStream offset/count out of bounds")
            return -1
        }
        if count == 0 { return 0 }
        while let raw = current {
            let copied = __kk_input_stream_read_range(raw, bytes, offset, count, outThrown)
            if let outThrown, outThrown.pointee != 0 { return -1 }
            if copied != -1 { return copied }
            if !advance(outThrown) { return -1 }
        }
        return -1
    }

    func readByte() -> Int { readByte(nil) }

    func available(_ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
        current.map { __kk_input_stream_available_throwing($0, outThrown) } ?? 0
    }

    func available() -> Int { available(nil) }

    func readAllBytes(_ outThrown: UnsafeMutablePointer<Int>? = nil) -> [Int] {
        var result: [Int] = []
        while true {
            let byte = readByte(outThrown)
            if let outThrown, outThrown.pointee != 0 { return [] }
            if byte == -1 { return result }
            result.append(Int(Int8(truncatingIfNeeded: byte)))
        }
    }

    func close() { close(nil) }

    func close(_ outThrown: UnsafeMutablePointer<Int>? = nil) {
        let streams = childRefs
        current = nil
        remaining = nil
        var firstFailure = 0
        for raw in streams {
            var failure = 0
            _ = __kk_input_stream_close_throwing(raw, &failure)
            if failure != 0 {
                if firstFailure == 0 { firstFailure = failure }
                else if failure != firstFailure { _ = __kk_throwable_appendSuppressed(firstFailure, failure) }
            }
        }
        outThrown?.pointee = firstFailure
    }
}

protocol RuntimeOutputStreamSink: AnyObject {
    func write(_ data: Data) throws
    func writeByte(_ value: UInt8) throws
    func flush() throws
    func close()
    func closeThrowing() throws
}

extension RuntimeOutputStreamSink {
    func writeByte(_ value: UInt8) throws { try write(Data([value])) }
    func closeThrowing() throws { close() }
}

/// BufferedOutputStream's single-byte and bulk-write policies are distinct:
/// a full buffer waits until the next write, while a bulk chunk at least as
/// large as the capacity bypasses the buffer after flushing earlier bytes.
final class RuntimeBufferedOutputStreamSink: RuntimeOutputStreamSink, RuntimeChildReferenceProviding {
    private let downstream: RuntimeOutputStreamBox
    private let downstreamRaw: Int
    private let capacity: Int
    private let lock = NSRecursiveLock()
    private var pending = Data()
    private var closed = false

    init(downstream: RuntimeOutputStreamBox, downstreamRaw: Int, capacity: Int) {
        precondition(capacity > 0)
        self.downstream = downstream
        self.downstreamRaw = downstreamRaw
        self.capacity = capacity
    }

    var childRefs: [Int] { [downstreamRaw] }

    func writeByte(_ value: UInt8) throws {
        lock.lock()
        defer { lock.unlock() }
        if pending.count == capacity { try flushBuffer() }
        pending.append(value)
    }

    func write(_ data: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        if data.count >= capacity {
            try flushBuffer()
            try downstream.write(data)
            return
        }
        if data.count > capacity - pending.count { try flushBuffer() }
        pending.append(data)
    }

    func writeRange(_ arrayRaw: Int, offset: Int, count: Int) throws {
        lock.lock()
        defer { lock.unlock() }
        let array = runtimeArrayBox(from: arrayRaw)
        let list = runtimeListBox(from: arrayRaw)
        guard let size = array?.count ?? list?.count else {
            throw RuntimeKotlinThrownError(thrownRaw: runtimeAllocateIllegalArgumentException(message: "expected ByteArray"))
        }
        guard offset >= 0, count >= 0, offset <= size - count else {
            throw RuntimeKotlinThrownError(thrownRaw: runtimeAllocateIndexOutOfBoundsException(message: "offset/count out of bounds"))
        }
        if count == 0 { return }
        if count >= capacity {
            try flushBuffer()
            // Preserve the original range transaction when the downstream
            // callback supports it; BufferedOutputStream also bypasses its
            // storage for writes at least as large as its capacity.
            if try downstream.writeKotlinRange(arrayRaw, offset: offset, count: count) { return }
            let values = (offset ..< offset + count).map { array?[$0] ?? kk_unbox_int(list?[$0] ?? 0) }
            try downstream.writeBytes(values)
            return
        }
        let values = (offset ..< offset + count).map { UInt8(truncatingIfNeeded: array?[$0] ?? kk_unbox_int(list?[$0] ?? 0)) }
        if count > capacity - pending.count { try flushBuffer() }
        pending.append(contentsOf: values)
    }

    func flush() throws {
        lock.lock()
        defer { lock.unlock() }
        try flushBuffer()
        try downstream.flush()
    }

    func close() { try? closeThrowing() }

    func closeThrowing() throws {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true

        // Match FilterOutputStream: close is attempted even on a failed
        // flush; a close failure takes precedence, with flush suppressed.
        var flushFailure = 0
        var pinnedFailure = 0
        defer { if pinnedFailure != 0 { _ = kk_unpin_object(pinnedFailure) } }
        do { try flush() }
        catch {
            flushFailure = kotlinIOFailure(error)
            pinnedFailure = kk_pin_object(flushFailure)
        }
        do { try downstream.closeThrowing() }
        catch {
            let closeFailure = kotlinIOFailure(error)
            if flushFailure != 0 { _ = __kk_throwable_appendSuppressed(closeFailure, flushFailure) }
            throw RuntimeKotlinThrownError(thrownRaw: closeFailure)
        }
        if flushFailure != 0 { throw RuntimeKotlinThrownError(thrownRaw: flushFailure) }
    }

    private func flushBuffer() throws {
        guard !pending.isEmpty else { return }
        try downstream.write(pending)
        pending.removeAll(keepingCapacity: true)
    }

    private func kotlinIOFailure(_ error: Error) -> Int {
        (error as? RuntimeKotlinThrownError)?.thrownRaw
            ?? runtimeAllocateIOException(message: error.localizedDescription)
    }
}

final class RuntimeFileHandleOutputStreamSink: RuntimeOutputStreamSink {
    private let fileHandle: FileHandle
    private var closed: Bool

    init(fileHandle: FileHandle) {
        self.fileHandle = fileHandle
        self.closed = false
    }

    func write(_ data: Data) throws {
        guard !closed else { return }
        try fileHandle.write(contentsOf: data)
    }

    func flush() throws {
        guard !closed else { return }
        try fileHandle.synchronize()
    }

    func close() {
        guard !closed else { return }
        try? fileHandle.close()
        closed = true
    }

    func closeThrowing() throws {
        guard !closed else { return }
        defer { closed = true }
        try fileHandle.close()
    }

}

struct RuntimeKotlinThrownError: Error {
    let thrownRaw: Int
}

/// Each callback is a KSwiftK closure stored as a (fnPtr, closureRaw) pair:
/// `write: (ByteArray) -> Unit` is invoked through the collection-HOF
/// entry-point convention and `flush`/`close: () -> Unit` through the closure
/// thunk convention — the same conventions the `__kk_synchronized` /
/// `kk_worker_execute` bridges use. The `write` argument is passed as a
/// `RuntimeArrayBox`, which is the runtime representation of `ByteArray`.
final class RuntimeKotlinOutputStreamSink: RuntimeOutputStreamSink {
    private let writeFnPtr: Int
    private let writeClosureRaw: Int
    private let flushFnPtr: Int
    private let flushClosureRaw: Int
    private let closeFnPtr: Int
    private let closeClosureRaw: Int

    init(
        writeFnPtr: Int,
        writeClosureRaw: Int,
        flushFnPtr: Int,
        flushClosureRaw: Int,
        closeFnPtr: Int,
        closeClosureRaw: Int
    ) {
        self.writeFnPtr = writeFnPtr
        self.writeClosureRaw = writeClosureRaw
        self.flushFnPtr = flushFnPtr
        self.flushClosureRaw = flushClosureRaw
        self.closeFnPtr = closeFnPtr
        self.closeClosureRaw = closeClosureRaw
    }

    func write(_ data: Data) throws {
        let arrayBox = RuntimeArrayBox(length: data.count)
        for (index, byte) in data.enumerated() {
            arrayBox[index] = Int(Int8(bitPattern: byte))
        }
        let arrayRaw = registerRuntimeObject(arrayBox)
        runtimeRegisterArrayType(rawValue: arrayRaw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray"))
        var thrown = 0
        _ = runtimeInvokeCollectionLambda1(
            fnPtr: writeFnPtr,
            closureRaw: writeClosureRaw,
            value: arrayRaw,
            outThrown: &thrown
        )
        if thrown != 0 {
            throw RuntimeKotlinThrownError(thrownRaw: thrown)
        }
    }

    func flush() throws {
        var thrown = 0
        _ = runtimeInvokeClosureThunk(
            fnPtr: flushFnPtr,
            closureRaw: flushClosureRaw,
            outThrown: &thrown
        )
        if thrown != 0 {
            throw RuntimeKotlinThrownError(thrownRaw: thrown)
        }
    }

    func close() { try? closeThrowing() }

    func closeThrowing() throws {
        var thrown = 0
        _ = runtimeInvokeClosureThunk(fnPtr: closeFnPtr, closureRaw: closeClosureRaw, outThrown: &thrown)
        if thrown != 0 { throw RuntimeKotlinThrownError(thrownRaw: thrown) }
    }
}

final class RuntimeOutputStreamBox: RuntimeChildReferenceProviding {
    private let sink: RuntimeOutputStreamSink

    init(fileHandle: FileHandle) {
        self.sink = RuntimeFileHandleOutputStreamSink(fileHandle: fileHandle)
    }

    init(sink: RuntimeOutputStreamSink) {
        self.sink = sink
    }

    func writeByte(_ value: Int) throws {
        let byte = UInt8(truncatingIfNeeded: value)
        try sink.writeByte(byte)
    }

    func writeBytes(_ values: [Int]) throws {
        let bytes = values.map { UInt8(truncatingIfNeeded: $0) }
        try sink.write(Data(bytes))
    }

    func write(_ data: Data) throws {
        try sink.write(data)
    }

    func flush() throws {
        try sink.flush()
    }

    func close() { sink.close() }

    func closeThrowing() throws { try sink.closeThrowing() }

    func writeKotlinRange(_ array: Int, offset: Int, count: Int) throws -> Bool {
        if let buffered = sink as? RuntimeBufferedOutputStreamSink {
            try buffered.writeRange(array, offset: offset, count: count)
            return true
        }
        guard let callback = sink as? RuntimeKotlinRangeOutputStreamSink else { return false }
        try callback.writeRange(array, offset: offset, count: count)
        return true
    }

    var childRefs: [Int] { (sink as? RuntimeChildReferenceProviding)?.childRefs ?? [] }

    var hasKotlinDescription: Bool { sink is RuntimeKotlinRangeOutputStreamSink }

    func kotlinDescription(_ thrown: UnsafeMutablePointer<Int>?) -> Int? {
        (sink as? RuntimeKotlinRangeOutputStreamSink)?.kotlinDescription(thrown)
    }

    var byteArraySink: RuntimeByteArrayOutputStreamSink? { sink as? RuntimeByteArrayOutputStreamSink }
    var isBufferedOutputStream: Bool { sink is RuntimeBufferedOutputStreamSink }

}

protocol RuntimeJavaWriter: AnyObject {
    func write(_ text: String) throws
    func flush() throws
    func closeThrowing() throws
}

final class RuntimeStringWriterBox: RuntimeJavaWriter {
    private var units: [UInt16]

    init(initialCapacity: Int?) {
        units = []
        if let initialCapacity {
            units.reserveCapacity(initialCapacity)
        }
    }

    func write(_ text: String) {
        runtimeAppendKotlinUTF16CodeUnits(of: text, to: &units)
    }

    func flush() {}

    func closeThrowing() throws {}

    func stringValue() -> String { runtimeKotlinStringFromUTF16CodeUnits(units) }
}

final class RuntimeBufferedWriterBox: RuntimeJavaWriter {
    private let fileHandle: FileHandle?
    private let stream: RuntimeOutputStreamBox?
    private let upstreamWriter: (any RuntimeJavaWriter)?
    private let charsetTag: CharsetTag?
    private var buffer: Data
    private var pendingText: String
    private let bufferSize: Int
    private let encoding: String.Encoding
    private var closed: Bool

    init(fileHandle: FileHandle, bufferSize: Int = 8192, encoding: String.Encoding = .utf8) {
        self.fileHandle = fileHandle
        self.stream = nil
        self.upstreamWriter = nil
        self.charsetTag = nil
        self.buffer = Data()
        self.pendingText = ""
        self.bufferSize = max(1, bufferSize)
        self.encoding = encoding
        self.closed = false
    }

    init(stream: RuntimeOutputStreamBox, charsetTag: CharsetTag, bufferSize: Int = 8192) {
        self.fileHandle = nil
        self.stream = stream
        self.upstreamWriter = nil
        self.charsetTag = charsetTag
        self.buffer = Data()
        self.pendingText = ""
        self.bufferSize = max(1, bufferSize)
        self.encoding = .utf8
        self.closed = false
    }

    init(writer: any RuntimeJavaWriter, bufferSize: Int = 8192) {
        self.fileHandle = nil
        self.stream = nil
        self.upstreamWriter = writer
        self.charsetTag = nil
        self.buffer = Data()
        self.pendingText = ""
        self.bufferSize = max(1, bufferSize)
        self.encoding = .utf8
        self.closed = false
    }

    func write(_ text: String) throws {
        guard !closed else { throw RuntimeKotlinThrownError(thrownRaw: runtimeAllocateIOException(message: "Stream closed")) }
        if upstreamWriter != nil {
            pendingText.append(text)
            if pendingText.utf16.count >= bufferSize {
                try flushBuffer()
            }
            return
        }
        let data: Data
        if let charsetTag {
            data = Data(runtimeCharsetEncodedBytes(text, tag: charsetTag).map { UInt8(truncatingIfNeeded: $0) })
        } else {
            guard let encoded = text.data(using: encoding) ?? text.data(using: .utf8) else { return }
            data = encoded
        }
        buffer.append(data)
        if buffer.count >= bufferSize {
            try flushBuffer()
        }
    }

    func newLine() throws {
        try write("\n")
    }

    func flush() throws {
        guard !closed else { throw RuntimeKotlinThrownError(thrownRaw: runtimeAllocateIOException(message: "Stream closed")) }
        try flushBuffer()
        if let upstreamWriter { try upstreamWriter.flush() }
        else if let stream { try stream.flush() }
        else { try fileHandle?.synchronize() }
    }

    func close() { try? closeThrowing() }

    func closeThrowing() throws {
        guard !closed else { return }
        defer { closed = true }
        do { try flush() }
        catch {
            try? stream?.closeThrowing()
            try? fileHandle?.close()
            try? upstreamWriter?.closeThrowing()
            throw error
        }
        if let upstreamWriter { try upstreamWriter.closeThrowing() }
        else if let stream { try stream.closeThrowing() }
        else { try fileHandle?.close() }
    }

    deinit {
        close()
    }

    private func flushBuffer() throws {
        if let upstreamWriter {
            guard !pendingText.isEmpty else { return }
            try upstreamWriter.write(pendingText)
            pendingText = ""
            return
        }
        guard !buffer.isEmpty else { return }
        if let stream { try stream.write(buffer) }
        else { try fileHandle?.write(contentsOf: buffer) }
        buffer.removeAll(keepingCapacity: true)
    }
}

/// `RuntimeReaderCharSource` over a Kotlin-source `java.io.Reader` subclass
/// object (StringReader, user-defined subclasses — KUU-4031).
///
/// `java.io.Reader` declares `read(CharArray, Int, Int)` as its sole virtual
/// member, so every subclass override lands in vtable slot
/// `RuntimeIoStreamVTableSlot.readerReadChars`; `close()` resolves through
/// the registered Closeable itable entry. Both are invoked with the Kotlin
/// object's own handle plus the hidden thrown channel, exactly like a
/// source-level virtual call. Reads are buffered in UTF-16 code units so
/// `read()` reports Kotlin Char units and lone surrogates survive as the
/// internal surrogate-marker encoding.
final class RuntimeKotlinReaderCharSource: RuntimeReaderCharSource, RuntimeChildReferenceProviding {
    let readerRaw: Int
    private var pendingUnits: [UInt16] = []
    private var readOffset = 0
    private var reachedEOF = false
    private var closed = false
    private var pushbackUnit: UInt16?
    private(set) var thrown: Int = 0

    init(readerRaw: Int) {
        self.readerRaw = readerRaw
    }

    var childRefs: [Int] { [readerRaw] }

    private var pendingByteCount: Int {
        pendingUnits.count - readOffset
    }

    func read() -> Int {
        if let unit = pushbackUnit {
            pushbackUnit = nil
            return Int(unit)
        }
        if pendingByteCount == 0 {
            refill()
        }
        guard pendingByteCount > 0 else { return -1 }
        defer { readOffset += 1 }
        return Int(pendingUnits[readOffset])
    }

    func ready() -> Bool {
        guard !closed, thrown == 0 else { return false }
        if pushbackUnit != nil || pendingByteCount > 0 { return true }
        refill()
        return pendingByteCount > 0
    }

    func readText() throws -> String {
        guard !closed else { throw RuntimeThrownHandle(runtimeAllocateIOException(message: "Stream closed")) }
        var units: [UInt16] = []
        if let unit = pushbackUnit {
            pushbackUnit = nil
            units.append(unit)
        }
        while true {
            if pendingByteCount == 0 {
                refill()
            }
            guard pendingByteCount > 0 else { break }
            units.append(contentsOf: pendingUnits[readOffset...])
            readOffset = pendingUnits.count
        }
        if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        return runtimeKotlinStringFromUTF16CodeUnits(units)
    }

    func readLine() -> String? {
        guard !closed else { return nil }
        var units: [UInt16] = []
        while true {
            let next = read()
            if next < 0 {
                guard !units.isEmpty else { return nil }
                break
            }
            let unit = UInt16(truncatingIfNeeded: next)
            if unit == 0x0A { break }
            if unit == 0x0D {
                let following = read()
                if following >= 0, UInt16(truncatingIfNeeded: following) != 0x0A {
                    pushbackUnit = UInt16(truncatingIfNeeded: following)
                }
                break
            }
            units.append(unit)
        }
        return runtimeKotlinStringFromUTF16CodeUnits(units)
    }

    func close() {
        guard !closed else { return }
        closed = true
        pendingUnits = []
        readOffset = 0
        pushbackUnit = nil
        for fqName in ["kotlin.io.Closeable", "java.io.Closeable",
                       "kotlin.AutoCloseable", "java.lang.AutoCloseable"] {
            let entry = kk_itable_lookup_dynamic(readerRaw, Int(runtimeStableNominalTypeID(fqName: fqName)), 0)
            guard entry != 0, let fnPtr = UnsafeRawPointer(bitPattern: entry) else { continue }
            let closeEntry = unsafeBitCast(fnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var failure = 0
            _ = closeEntry(readerRaw, &failure)
            if failure != 0, thrown == 0 { thrown = failure }
            return
        }
    }

    /// Dispatches the Kotlin object's vtable `read(CharArray, Int, Int)`
    /// directly into the caller's buffer — no `pendingUnits` staging — so
    /// chained bulk reads resume exactly where the previous call stopped
    /// (KUU-4044). The charSource instances `__kk_reader_read_range` builds
    /// are transient: any chars `refill()` pulled beyond the caller's
    /// `length` would be dropped with the instance. Returns the subclass's
    /// own count (or -1 at EOF / on a missing entry); Kotlin throwables
    /// surface through `thrown` and `outThrown` like a source-level call.
    func readRangeInto(
        bufferRaw: Int,
        offset: Int,
        length: Int,
        outThrown: UnsafeMutablePointer<Int>?
    ) -> Int {
        let entry = kk_vtable_lookup(readerRaw, RuntimeIoStreamVTableSlot.readerReadChars)
        guard let fnPtr = UnsafeRawPointer(bitPattern: entry) else { return -1 }
        let readRange = unsafeBitCast(
            fnPtr,
            to: (@convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        var failure = 0
        let count = readRange(readerRaw, bufferRaw, offset, length, &failure)
        if failure != 0 {
            thrown = failure
            outThrown?.pointee = failure
            return -1
        }
        return count
    }

    private func refill() {
        guard pendingByteCount == 0, !reachedEOF, !closed, thrown == 0 else { return }
        let buffer = RuntimeArrayBox(length: 4096)
        let bufferRaw = registerRuntimeObject(buffer)
        runtimeRegisterArrayType(
            rawValue: bufferRaw,
            typeID: runtimeStableNominalTypeID(fqName: "kotlin.CharArray")
        )
        let entry = kk_vtable_lookup(readerRaw, RuntimeIoStreamVTableSlot.readerReadChars)
        guard let fnPtr = UnsafeRawPointer(bitPattern: entry) else {
            reachedEOF = true
            return
        }
        let readRange = unsafeBitCast(
            fnPtr,
            to: (@convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        var failure = 0
        let count = readRange(readerRaw, bufferRaw, 0, buffer.count, &failure)
        if failure != 0 {
            thrown = failure
            reachedEOF = true
            return
        }
        if count <= 0 {
            reachedEOF = true
            return
        }
        pendingUnits = buffer.elements.prefix(count).map { UInt16(truncatingIfNeeded: kk_unbox_char($0)) }
        readOffset = 0
    }
}
