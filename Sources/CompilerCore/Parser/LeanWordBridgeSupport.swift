import Foundation

enum LeanBatchCall {
    typealias EntryPoint = @convention(c) (
        UInt32, UnsafePointer<UInt64>?, UInt, UnsafeMutablePointer<UInt64>?, UInt, UnsafeMutablePointer<UInt>
    ) -> Int32

    enum Failure: Int32, Error {
        case unsupportedVersion = 1
        case invalidBuffer = 2
        case inputOutOfBounds = 3
        case outputTooSmall = 4
        case leanFailure = 5
        case runtimeUnavailable = 6

        case invalidResponse = -1
        case missingEntryPoint = -2
    }

    static let abiVersion: UInt32 = 1

    static func invoke(
        _ entryPoint: EntryPoint?, input: [UInt64], outputCapacity: Int, version: UInt32 = abiVersion
    ) -> Result<[UInt64], Failure> {
        guard let entryPoint else { return .failure(.missingEntryPoint) }
        guard outputCapacity >= 0 else { return .failure(.invalidBuffer) }
        var output = [UInt64](repeating: 0, count: outputCapacity)
        var written: UInt = 0
        let status = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entryPoint(
                    version, inputBuffer.baseAddress, UInt(inputBuffer.count),
                    outputBuffer.baseAddress, UInt(outputBuffer.count), &written
                )
            }
        }
        guard status >= 0 else { return .failure(.invalidResponse) }
        guard status == 0 else { return .failure(Failure(rawValue: status) ?? .invalidResponse) }
        guard written <= UInt(outputCapacity) else { return .failure(.invalidResponse) }
        guard written > 0 else { return .success([]) }
        // The private output array can keep its storage. Trim only the
        // unused suffix rather than materializing another array.
        let unused = output.count - Int(written)
        if unused > 0 {
            output.removeLast(unused)
        }
        return .success(output)
    }
}

extension LeanParser {
    /// Read a length-prefixed UTF-8 string from a nonnegative cursor.
    /// Once a valid header is consumed, payload failure leaves the cursor after that header.
    static func readCountedUTF8(_ words: [UInt64], at offset: inout Int) -> String? {
        let count = words.count
        guard offset < count, words[offset] <= UInt64(Int.max) else { return nil }
        let byteCount = Int(words[offset])
        offset += 1
        guard byteCount <= count - offset else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in offset ..< offset + byteCount {
            let word = words[index]
            guard word <= 255 else { return nil }
            bytes.append(UInt8(word))
        }
        offset += byteCount
        return String(decoding: bytes, as: UTF8.self)
    }
}

package enum LeanCLIArguments {
    static func encode(_ arguments: [String]) -> [UInt8] {
        var bytes: [UInt8] = []
        func appendLength(_ length: Int) {
            var littleEndian = UInt64(length).littleEndian
            withUnsafeBytes(of: &littleEndian) { bytes.append(contentsOf: $0) }
        }

        appendLength(arguments.count)
        for argument in arguments {
            let utf8 = argument.utf8
            appendLength(utf8.count)
            bytes.append(contentsOf: utf8)
        }
        return bytes
    }

    package static func shouldAppendWatchIncremental(to arguments: [String], emit: EmitMode) -> Bool {
        let result = LeanParser.runScan(WatchIncrementalInput(bytes: encode(arguments), isJVM: emit.isJVM))
        return requireLeanResult(result.flatMap { $0.valid ? $0.shouldAppend : nil })
    }
}

extension LeanParser {
    static func appendUInt64LE(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private typealias TypedWordBatch = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let typedWordBatchEntry = featureSymbol(
        "kswiftk_typed_invoke", as: TypedWordBatch.self
    )

    /// Runs one batch of rows of a single word-ABI operation through the
    /// generated typed dispatch. Returns nil when the binding or the
    /// operation is unavailable; individual rows are otherwise decoded in
    /// order.
    static func runWordBatch<Row: LeanWordRequest>(_ rows: [Row]) -> [Row.Result]? {
        guard let batch = typedWordBatchEntry, !rows.isEmpty,
              Row.inputWidth >= 0, Row.outputWidth >= 0
        else { return nil }
        let (inputRows, inputRowsOverflow) = rows.count.multipliedReportingOverflow(by: Row.inputWidth)
        let (inputCount, headerOverflow) = inputRows.addingReportingOverflow(1)
        let (outputCount, outputOverflow) = rows.count.multipliedReportingOverflow(by: Row.outputWidth)
        let (totalCount, totalOverflow) = inputCount.addingReportingOverflow(outputCount)
        guard !inputRowsOverflow, !headerOverflow, !outputOverflow, !totalOverflow,
              totalCount <= Int.max / MemoryLayout<UInt64>.stride
        else { return nil }

        func run(_ storage: UnsafeMutableBufferPointer<UInt64>) -> [Row.Result]? {
            guard let base = storage.baseAddress else { return nil }
            let input = UnsafeMutableBufferPointer(start: base, count: inputCount)
            let outputBase = base.advanced(by: inputCount)
            let output = UnsafeMutableBufferPointer(start: outputBase, count: outputCount)
            input[0] = Row.key
            for (index, row) in rows.enumerated() {
                row.encode(into: input, at: 1 + index * Row.inputWidth)
            }
            let written = batch(base, input.count, outputBase, output.count)
            guard written != UInt64.max, written == UInt64(output.count) else { return nil }
            let buffer = UnsafeBufferPointer(output)
            var results: [Row.Result] = []
            results.reserveCapacity(rows.count)
            for index in rows.indices {
                guard let decoded = Row.decode(buffer, at: index * Row.outputWidth) else { return nil }
                results.append(decoded)
            }
            return results
        }

        // Most typed plans have one row. Limit combined stack use to 2 KiB
        // independent of request width; larger batches use a heap buffer.
        if totalCount <= 256 {
            return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: totalCount) { storage in
                storage.initialize(repeating: 0)
                return run(storage)
            }
        }
        var storage = [UInt64](repeating: 0, count: totalCount)
        return storage.withUnsafeMutableBufferPointer { run($0) }
    }
}

/// One single-row word-ABI operation whose first input field is a variable
/// length byte array. The generated bindings conform each scan feature's
/// input type to this protocol.
protocol LeanScanRequest {
    associatedtype WordResult
    static var key: UInt64 { get }
    static var outputWidth: Int { get }
    static var fixedOutputWidth: Int { get }
    func encodeInvocationWords() -> [UInt64]
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WordResult?
}

extension LeanScanRequest {
    static var fixedOutputWidth: Int { outputWidth }

    /// The word ABI packs bytes little-endian, with zero padding in the
    /// final partial word. Full words can be loaded without per-byte shifts.
    static func encodeByteInvocationWords(_ bytes: [UInt8], fixedWordCount: Int) -> [UInt64] {
        let partial = bytes.count % MemoryLayout<UInt64>.size
        let fullWordBytes = bytes.count - partial
        let wordCount = fullWordBytes / MemoryLayout<UInt64>.size + (partial == 0 ? 0 : 1)
        let count = 2 + wordCount
        return [UInt64](unsafeUninitializedCapacity: count + fixedWordCount) { buffer, initializedCount in
            // Capacity is at least two; initialize only the header and payload.
            // Generated callers append their fixed fields afterward.
            let base = buffer.baseAddress!
            base.initialize(to: key)
            base.advanced(by: 1).initialize(to: UInt64(bytes.count))
            bytes.withUnsafeBytes { raw in
                for offset in stride(from: 0, to: fullWordBytes, by: MemoryLayout<UInt64>.size) {
                    let value = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
                    base.advanced(by: 2 + offset / MemoryLayout<UInt64>.size).initialize(to: value)
                }
                if partial != 0 {
                    var tail: UInt64 = 0
                    for index in 0 ..< partial {
                        tail |= UInt64(raw[fullWordBytes + index]) << (index * 8)
                    }
                    base.advanced(by: count - 1).initialize(to: tail)
                }
            }
            initializedCount = count
        }
    }
}

extension LeanParser {
    /// Decodes exactly the declared byte count from low-to-high bytes of each word.
    static func unpackBytes(_ words: ArraySlice<UInt64>, count: Int) -> [UInt8]? {
        guard count >= 0,
              words.count == count / 8 + (count % 8 == 0 ? 0 : 1)
        else { return nil }
        return (0 ..< count).map { index in
            UInt8(truncatingIfNeeded: words[words.startIndex + index / 8] >> (8 * (index % 8)))
        }
    }

    /// Runs one single-row scan operation through the generated typed
    /// dispatch. Returns nil when the binding or the operation is
    /// unavailable.
    static func runScan<Row: LeanScanRequest>(_ row: Row) -> Row.WordResult? {
        runScan(row, capacityBoost: 0)
    }

    /// `capacityBoost` covers outputs whose size depends on input values
    /// rather than input size (for example one pair per layout entry).
    static func runScan<Row: LeanScanRequest>(_ row: Row, capacityBoost: Int) -> Row.WordResult? {
        guard let batch = typedWordBatchEntry else { return nil }
        let input = row.encodeInvocationWords()
        // Variable-length outputs are bounded by the input word count plus
        // the fixed outputs and slack; an undersized buffer makes the Lean
        // side's writes exceed capacity, which the word-plan plumbing rejects
        // and the caller falls back — never a wrong answer.
        let fixedOnly = Row.fixedOutputWidth == Row.outputWidth
        let capacity = fixedOnly ? Row.outputWidth : input.count + Row.fixedOutputWidth + 64 + capacityBoost
        return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: capacity) { output in
            output.initialize(repeating: 0)
            let written = input.withUnsafeBufferPointer { inbuf in
                guard let inputBase = inbuf.baseAddress, let outputBase = output.baseAddress else { return UInt64.max }
                return batch(inputBase, inbuf.count, outputBase, capacity)
            }
            let valid = fixedOnly
                ? written == UInt64(Row.outputWidth)
                : written >= UInt64(Row.fixedOutputWidth) && written <= UInt64(capacity)
            guard written != UInt64.max, valid else { return nil }
            return Row.decode(UnsafeBufferPointer(output), at: 0, written: Int(written))
        }
    }
}

extension LeanParser {
    static func appendByteWords(_ bytes: some Collection<UInt8>, to words: inout [UInt64]) {
        words.append(UInt64(bytes.count))
        words.append(contentsOf: bytes.lazy.map(UInt64.init))
    }
}

enum LeanWordError: Error { case rejected }

protocol LeanWordRequest {
    associatedtype Result
    static var key: UInt64 { get }
    static var inputWidth: Int { get }
    static var outputWidth: Int { get }
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int)
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> Result?
}

struct LeanWordTransport: Sendable {
    typealias Entry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64
    let invoke: Entry

    private func withBuffers<R: LeanWordRequest, T>(
        _ type: R.Type, count: Int, encode: (UnsafeMutableBufferPointer<UInt64>) -> Void,
        decode: (UnsafeBufferPointer<UInt64>) throws -> T
    ) throws -> T {
        try withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 1 + count * R.inputWidth) { input in
            try withUnsafeTemporaryAllocation(of: UInt64.self, capacity: count * R.outputWidth) { output in
                input[0] = R.key
                encode(input)
                guard invoke(input.baseAddress, input.count, output.baseAddress, output.count) == output.count
                else { throw LeanWordError.rejected }
                return try decode(UnsafeBufferPointer(output))
            }
        }
    }

    func call<R: LeanWordRequest>(_ row: R) throws -> R.Result {
        try withBuffers(R.self, count: 1, encode: { row.encode(into: $0, at: 1) },
                        decode: {
                            guard let decoded = R.decode($0, at: 0) else { throw LeanWordError.rejected }
                            return decoded
                        })
    }

    func call<R: LeanWordRequest>(_ rows: [R]) throws -> [R.Result] {
        try withBuffers(R.self, count: rows.count, encode: { input in
            for (index, row) in rows.enumerated() {
                row.encode(into: input, at: 1 + index * R.inputWidth)
            }
        }, decode: { output in
            try rows.indices.map {
                guard let decoded = R.decode(output, at: $0 * R.outputWidth) else { throw LeanWordError.rejected }
                return decoded
            }
        })
    }
}

extension LeanParser {
    static func appendManifestString(_ string: String?, to input: inout [UInt64]) {
        guard let string else {
            input.append(0)
            input.append(0)
            return
        }
        let units = string.utf16.map(UInt64.init)
        input.append(1)
        input.append(UInt64(units.count))
        input.append(contentsOf: units)
    }

    static let wordTransport = featureSymbol("kswiftk_typed_invoke", as: LeanWordTransport.Entry.self)
        .map(LeanWordTransport.init)
}
