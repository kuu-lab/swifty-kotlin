import Foundation
import RuntimeABI

private func base64StringFromRaw(_ raw: Int) -> String? {
    if raw == runtimeNullSentinelInt { return nil }
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return extractString(from: ptr)
}

final class RuntimeBase64EncodingOutputStreamSink: RuntimeOutputStreamSink {
    private let downstream: RuntimeOutputStreamBox
    private let alphabet: [UInt8]
    private let addPadding: Bool
    private var pending: [UInt8] = []

    init(downstream: RuntimeOutputStreamBox, alphabet: [UInt8], addPadding: Bool) {
        self.downstream = downstream
        self.alphabet = alphabet
        self.addPadding = addPadding
    }

    func write(_ data: Data) throws {
        let buf = pending + Array(data)
        var idx = 0
        var encoded: [UInt8] = []
        while idx + 2 < buf.count {
            let b0 = buf[idx]
            let b1 = buf[idx + 1]
            let b2 = buf[idx + 2]
            encoded.append(alphabet[Int(b0 >> 2)])
            encoded.append(alphabet[Int(((b0 & 0x03) << 4) | (b1 >> 4))])
            encoded.append(alphabet[Int(((b1 & 0x0F) << 2) | (b2 >> 6))])
            encoded.append(alphabet[Int(b2 & 0x3F)])
            idx += 3
        }
        pending = Array(buf[idx...])
        if !encoded.isEmpty {
            try downstream.write(Data(encoded))
        }
    }

    func flush() throws {
        // Flushing the downstream must not terminate a partial Base64 group.
        // It can still be completed by subsequent writes.
        try downstream.flush()
    }

    private func finishPending() throws {
        if !pending.isEmpty {
            var encoded: [UInt8] = []
            let b0 = pending[0]
            if pending.count == 1 {
                encoded.append(alphabet[Int(b0 >> 2)])
                encoded.append(alphabet[Int((b0 & 0x03) << 4)])
                if addPadding { encoded += [0x3D, 0x3D] }
            } else {
                let b1 = pending[1]
                encoded.append(alphabet[Int(b0 >> 2)])
                encoded.append(alphabet[Int(((b0 & 0x03) << 4) | (b1 >> 4))])
                encoded.append(alphabet[Int((b1 & 0x0F) << 2)])
                if addPadding { encoded.append(0x3D) }
            }
            pending = []
            try downstream.write(Data(encoded))
        }
    }

    func close() {
        // Only close finalizes padding. Preserve the existing close path's
        // failure handling and downstream close ordering.
        do {
            try finishPending()
            try flush()
        } catch {}
        downstream.close()
    }
}

private func makeBase64EncodingOutputStream(
    from streamRaw: Int,
    alphabet: [UInt8],
    addPadding: Bool
) -> RuntimeOutputStreamBox? {
    guard let downstream = runtimeOutputStreamBox(from: streamRaw) else {
        return nil
    }
    let sink = RuntimeBase64EncodingOutputStreamSink(
        downstream: downstream,
        alphabet: alphabet,
        addPadding: addPadding
    )
    return RuntimeOutputStreamBox(sink: sink)
}

@_cdecl("__kk_output_stream_encodingWith")
public func kk_output_stream_encodingWith(_ streamRaw: Int, _ alphabetRaw: Int, _ addPaddingRaw: Int) -> Int {
    let alphabet = Array((base64StringFromRaw(alphabetRaw) ?? "").utf8)
    let addPadding = addPaddingRaw != 0
    guard let encodingStream = makeBase64EncodingOutputStream(
        from: streamRaw,
        alphabet: alphabet,
        addPadding: addPadding
    ) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_output_stream_encodingWith received invalid OutputStream handle")
    }
    return runtimeRegisterIoStream(encodingStream, fqName: "java.io.OutputStream", input: false)
}

@_cdecl("__kk_simple_date_format_parse")
public func kk_simple_date_format_parse(_ patternRaw: Int, _ sourceRaw: Int) -> Int {
    guard let pattern = runtimeStringFromRaw(patternRaw),
          let source = runtimeStringFromRaw(sourceRaw)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: SimpleDateFormat.parse received an invalid string handle")
    }

    let formatter = DateFormatter()
    formatter.locale = .current
    formatter.timeZone = .current
    formatter.isLenient = true
    formatter.dateFormat = pattern

    guard let date = formatter.date(from: source) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: SimpleDateFormat.parse could not parse the input")
    }
    let epochMilliseconds = date.timeIntervalSince1970 * 1_000
    guard epochMilliseconds.isFinite,
          epochMilliseconds >= Double(Int.min),
          epochMilliseconds < Double(Int.max)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: SimpleDateFormat.parse result is outside the supported range")
    }
    return Int(epochMilliseconds.rounded(.towardZero))
}

/// kind: 0=date, 1=time, 2=date+time; style: 0=short, 1=medium, 2=long, 3=full.
@_cdecl("__kk_messageformat_datetime")
public func __kk_messageformat_datetime(_ kind: Int, _ style: Int, _ millis: Int, _ localeRaw: Int) -> Int {
    let box = runtimeLocaleBox(from: localeRaw)
    let formatter = DateFormatter()
    formatter.locale = box?.locale ?? .current
    formatter.timeZone = .current
    let formatterStyle: DateFormatter.Style
    switch style {
    case 0: formatterStyle = .short
    case 2: formatterStyle = .long
    case 3: formatterStyle = .full
    default: formatterStyle = .medium
    }
    switch kind {
    case 0:
        formatter.dateStyle = formatterStyle
        formatter.timeStyle = .none
    case 1:
        formatter.dateStyle = .none
        formatter.timeStyle = formatterStyle
    default:
        formatter.dateStyle = formatterStyle
        formatter.timeStyle = formatterStyle
    }
    let date = Date(timeIntervalSince1970: Double(millis) / 1_000)
    return runtimeMakeStringRaw(formatter.string(from: date))
}

@_cdecl("__kk_simple_date_format_format")
public func __kk_simple_date_format_format(_ patternRaw: Int, _ millis: Int, _ localeRaw: Int) -> Int {
    guard let pattern = runtimeStringFromRaw(patternRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: SimpleDateFormat.format received an invalid pattern handle")
    }
    let box = runtimeLocaleBox(from: localeRaw)
    let formatter = DateFormatter()
    formatter.locale = box?.locale ?? .current
    formatter.timeZone = .current
    formatter.isLenient = true
    formatter.dateFormat = pattern
    let date = Date(timeIntervalSince1970: Double(millis) / 1_000)
    return runtimeMakeStringRaw(formatter.string(from: date))
}

@_cdecl("kk_compare_any")
public func kk_compare_any(_ lhsRaw: Int, _ rhsRaw: Int) -> Int {
    if let comparableResult = runtimeCompareComparableValues(lhs: lhsRaw, rhs: rhsRaw) {
        return comparableResult
    }
    if lhsRaw == rhsRaw {
        return 0
    }
    if lhsRaw == runtimeNullSentinelInt {
        return -1
    }
    if rhsRaw == runtimeNullSentinelInt {
        return 1
    }
    if let lhsString = runtimeStringFromRaw(lhsRaw),
       let rhsString = runtimeStringFromRaw(rhsRaw)
    {
        return runtimeCompareStrings(lhsString, rhsString)
    }

    if let scalarResult = runtimeCompareScalarValues(lhsRaw, rhsRaw) {
        return scalarResult
    }

    return lhsRaw < rhsRaw ? -1 : 1
}

func runtimeCompareStrings(_ lhs: String, _ rhs: String) -> Int {
    var lhsIterator = KotlinStringSurrogateEncoding.UTF16CodeUnits(lhs).makeIterator()
    var rhsIterator = KotlinStringSurrogateEncoding.UTF16CodeUnits(rhs).makeIterator()
    while true {
        switch (lhsIterator.next(), rhsIterator.next()) {
        case let (lhsUnit?, rhsUnit?):
            let difference = Int(lhsUnit) - Int(rhsUnit)
            if difference != 0 {
                return difference
            }
        case (nil, nil):
            return 0
        case (.some, nil):
            return 1 + countRemaining(lhsIterator)
        case (nil, .some):
            return -(1 + countRemaining(rhsIterator))
        }
    }
}

private func countRemaining(_ iterator: KotlinStringSurrogateEncoding.UTF16CodeUnits.Iterator) -> Int {
    var iterator = iterator
    var count = 0
    while iterator.next() != nil {
        count += 1
    }
    return count
}

struct RuntimeFormatError: Error {
    let kind: String
    let message: String
}

private final class RuntimeFormatExceptionBox: RuntimeThrowableBox {
    let kind: String

    init(_ error: RuntimeFormatError) {
        kind = error.kind
        super.init(message: error.message, cause: 0)
    }

    override var exceptionFQName: String { "java.util.\(kind)" }
    override var exceptionHierarchyFQNames: [String] {
        [exceptionFQName, "java.util.IllegalFormatException", "kotlin.IllegalArgumentException",
         "kotlin.RuntimeException", "kotlin.Exception", "kotlin.Throwable"]
    }
    override var renderedMessage: String { runtimeRenderedExceptionMessage(kind, message) }
}

func runtimeAllocateFormatException(_ error: RuntimeFormatError) -> Int {
    runtimeRegisterThrowable(RuntimeFormatExceptionBox(error))
}

public func kk_string_equals(_ strRaw: Int, _ otherRaw: Int) -> Int {
    if otherRaw == runtimeNullSentinelInt {
        return kk_box_bool(0)
    }
    return kk_box_bool(__kk_string_compareTo_member(strRaw, otherRaw) == 0 ? 1 : 0)
}

@_cdecl("__kk_string_equals_flat")
public func __kk_string_equals_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int,
    _ otherData: UnsafePointer<UInt8>?,
    _ otherLength: Int,
    _ otherByteCount: Int,
    _ otherHash: Int
) -> Int {
    if data == nil || otherData == nil {
        return (data == nil && otherData == nil) ? 1 : 0
    }
    let source = runtimeStringFromFlatFields(data: data, length: length, byteCount: byteCount, hash: hash)
    let other = runtimeStringFromFlatFields(data: otherData, length: otherLength, byteCount: otherByteCount, hash: otherHash)
    return runtimeStringsEqual(source, other) ? 1 : 0
}

@_cdecl("__kk_string_splitToSequence")
public func kk_string_splitToSequence(_ strRaw: Int, _ delimRaw: Int) -> Int {
    let source = runtimeStringFromRawOrPanic(strRaw, caller: #function)
    let delimiter = runtimeStringFromRawOrPanic(delimRaw, caller: #function)

    let splitStrings = runtimeSplitString(source, delimiter: delimiter).map { runtimeMakeStringRaw($0) }
    let seq = RuntimeSequenceBox(steps: [.source(elements: splitStrings)])
    return registerRuntimeObject(seq)
}

@_cdecl("__kk_string_joinToString")
public func __kk_string_joinToString(
    _ listRaw: Int,
    _ separatorRaw: Int,
    _ prefixRaw: Int,
    _ postfixRaw: Int
) -> Int {
    let separator = extractString(from: UnsafeMutableRawPointer(bitPattern: separatorRaw)) ?? ", "
    let prefix = extractString(from: UnsafeMutableRawPointer(bitPattern: prefixRaw)) ?? ""
    let postfix = extractString(from: UnsafeMutableRawPointer(bitPattern: postfixRaw)) ?? ""
    let elements = runtimeListBox(from: listRaw)?.values.map(runtimeElementToString) ?? []
    return runtimeMakeStringRaw(prefix + elements.joined(separator: separator) + postfix)
}

private struct RuntimeWeakLiteralBox {
    weak let box: RuntimeStringBox?
}

private struct LiteralByteKey: Hashable {
    let bytes: [UInt8]

    static func == (lhs: LiteralByteKey, rhs: LiteralByteKey) -> Bool {
        lhs.bytes == rhs.bytes
    }

    func hash(into hasher: inout Hasher) {
        bytes.withUnsafeBytes { hasher.combine(bytes: $0) }
    }
}

/// Only compiler literals and explicit intern() calls enter this pool.
/// Ordinary string construction must retain reference identity for AtomicReference.
final class RuntimeStringLiteralPool: @unchecked Sendable {
    private let lock = NSLock()
    // Swift String equality normalizes Unicode. Kotlin identity pooling must
    // keep distinct UTF-8/UTF-16 sequences (e.g. composed/decomposed accents).
    private var boxesByBytes: [LiteralByteKey: RuntimeWeakLiteralBox] = [:]
    private var insertionsUntilPruning = 64

    @discardableResult
    func pruneReleasedEntries() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return pruneReleasedEntriesWhileLocked()
    }

    private func pruneReleasedEntriesWhileLocked() -> Int {
        let previousCount = boxesByBytes.count
        boxesByBytes = boxesByBytes.filter { _, entry in
            guard let box = entry.box else { return false }
            let raw = Int(bitPattern: Unmanaged.passUnretained(box).toOpaque())
            return runtimeStringBox(fromRaw: raw) === box
        }
        insertionsUntilPruning = max(64, boxesByBytes.count)
        return previousCount - boxesByBytes.count
    }

    func intern(bytes: [UInt8], preferred: RuntimeStringBox? = nil) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let key = LiteralByteKey(bytes: bytes)
        if let box = boxesByBytes[key]?.box {
            let raw = Int(bitPattern: Unmanaged.passUnretained(box).toOpaque())
            if runtimeStringBox(fromRaw: raw) === box {
                return raw
            }
        }
        insertionsUntilPruning -= 1
        if insertionsUntilPruning == 0 {
            _ = pruneReleasedEntriesWhileLocked()
        }
        let box = preferred ?? RuntimeStringBox(String(decoding: bytes, as: UTF8.self))
        let raw: Int
        let existingRaw = Int(bitPattern: Unmanaged.passUnretained(box).toOpaque())
        if runtimeStringBox(fromRaw: existingRaw) === box {
            raw = existingRaw
        } else {
            raw = registerRuntimeObject(box)
        }
        boxesByBytes[key] = RuntimeWeakLiteralBox(box: box)
        return raw
    }
}

private let runtimeStringLiteralPool = RuntimeStringLiteralPool()

@_cdecl("__kk_string_literal_from_utf8")
public func __kk_string_literal_from_utf8(_ pointer: UnsafePointer<UInt8>, _ count: Int) -> Int {
    let bytes = Array(UnsafeBufferPointer(start: pointer, count: max(0, count)))
    return runtimeStringLiteralPool.intern(bytes: bytes)
}

func runtimeInternString(_ raw: Int) -> Int {
    guard let box = runtimeStringBox(fromRaw: raw) else { return raw }
    return runtimeStringLiteralPool.intern(bytes: Array(box.value.utf8), preferred: box)
}

func runtimeStringReplaceFirst(_ strRaw: Int, _ oldRaw: Int, _ newRaw: Int) -> Int {
    let source = runtimeStringFromRawOrPanic(strRaw, caller: #function)
    let oldValue = runtimeStringFromRawOrPanic(oldRaw, caller: #function)
    let newValue = runtimeStringFromRawOrPanic(newRaw, caller: #function)
    return runtimeMakeStringRaw(runtimeReplacingStringCodeUnits(source, old: oldValue, new: newValue, firstOnly: true))
}

@_cdecl("kk_string_replaceFirst_flat")
public func kk_string_replaceFirst_flat(
    _ data: UnsafePointer<UInt8>?, _ length: Int, _ byteCount: Int, _ hash: Int,
    _ oldData: UnsafePointer<UInt8>?, _ oldLength: Int, _ oldByteCount: Int, _ oldHash: Int,
    _ newData: UnsafePointer<UInt8>?, _ newLength: Int, _ newByteCount: Int, _ newHash: Int,
    _ outLength: UnsafeMutablePointer<Int>?, _ outByteCount: UnsafeMutablePointer<Int>?, _ outHash: UnsafeMutablePointer<Int>?
) -> UnsafeMutablePointer<UInt8>? {
    let raw = runtimeStringReplaceFirst(
        kk_string_from_flat(data, length, byteCount, hash),
        kk_string_from_flat(oldData, oldLength, oldByteCount, oldHash),
        kk_string_from_flat(newData, newLength, newByteCount, newHash)
    )
    guard let string = runtimeStringFromRaw(raw) else { return nil }
    return runtimeRegisterFlatString(string, outLength: outLength, outByteCount: outByteCount, outHash: outHash)
}
