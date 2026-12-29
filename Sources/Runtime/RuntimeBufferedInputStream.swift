import Foundation

final class RuntimeBufferedInputStreamBox: RuntimeInputStreamBox, RuntimeInputStreamThrowableCarrier {
    private let lock = NSRecursiveLock()
    private var upstreamRaw: Int?
    private var scratchRaw: Int
    private var scratch: RuntimeArrayBox?
    private var position = 0
    private var end = 0
    private var markPosition: Int?
    private var markLimit = 0
    private var pending = 0

    init(upstreamRaw: Int, scratchRaw: Int, scratch: RuntimeArrayBox) {
        self.upstreamRaw = upstreamRaw
        self.scratchRaw = scratchRaw
        self.scratch = scratch
        super.init(data: Data())
    }

    override var childRefs: [Int] {
        [upstreamRaw, scratchRaw == 0 ? nil : scratchRaw, pending == 0 ? nil : pending].compactMap { $0 }
    }

    var pendingReadThrowable: Int {
        defer { pending = 0 }
        return pending
    }

    private func synchronized<T>(_ work: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try work()
    }

    private func open() throws -> (Int, RuntimeArrayBox) {
        guard let upstreamRaw, let scratch else {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: "Stream closed"))
        }
        return (upstreamRaw, scratch)
    }

    private func refill() throws {
        let (upstream, initial) = try open()
        if let mark = markPosition {
            if position >= initial.count {
                if mark > 0 {
                    let retained = position - mark
                    for index in 0..<retained { initial[index] = initial[mark + index] }
                    position = retained
                    markPosition = 0
                } else if initial.count >= markLimit {
                    markPosition = nil
                    position = 0
                } else {
                    let size = min(markLimit, position > Int.max / 2 ? Int.max : position * 2)
                    guard size > position, size < Int(Int32.max) else {
                        throw RuntimeThrownHandle(kk_out_of_memory_error_new())
                    }
                    let next = RuntimeArrayBox(length: size)
                    for index in 0..<position { next[index] = initial[index] }
                    let raw = registerRuntimeObject(next)
                    let pin = kk_pin_object(raw)
                    runtimeRegisterArrayType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray"))
                    scratch = next
                    scratchRaw = raw
                    _ = kk_unpin_object(pin)
                }
            }
        } else {
            position = 0
        }
        let (_, buffer) = try open()
        end = position
        var thrown = 0
        let requested = buffer.count - position
        let read = __kk_input_stream_read_range(upstream, scratchRaw, position, requested, &thrown)
        if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        if read > requested {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: "Invalid input stream read count"))
        }
        if read > 0 { end += read }
    }

    func readCheckedByte() throws -> Int {
        try synchronized {
            _ = try open()
            if position >= end { try refill() }
            guard position < end, let scratch else { return -1 }
            defer { position += 1 }
            return Int(UInt8(truncatingIfNeeded: scratch[position]))
        }
    }

    override func readByte() -> Int {
        pending = 0
        do { return try readCheckedByte() }
        catch let error as RuntimeThrownHandle { pending = error.handle; return -1 }
        catch { pending = runtimeAllocateIOException(message: error.localizedDescription); return -1 }
    }

    func readCheckedRange(_ raw: Int, offset: Int, count: Int) throws -> Int {
        try synchronized {
            _ = try open()
            let array = runtimeArrayBox(from: raw)
            let list = runtimeListBox(from: raw)
            guard let size = array?.count ?? list?.count else {
                throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray"))
            }
            guard offset >= 0, count >= 0, offset <= size - count else {
                throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(message:
                    "Range [\(offset), \(offset) + \(count)) out of bounds for length \(size)"))
            }
            if count == 0 { return 0 }
            var copied = 0
            while copied < count {
                let (upstream, buffer) = try open()
                let remaining = count - copied
                if position >= end, remaining >= buffer.count, markPosition == nil, array != nil {
                    var thrown = 0
                    let read = __kk_input_stream_read_range(upstream, raw, offset + copied, remaining, &thrown)
                    if thrown != 0 { throw RuntimeThrownHandle(thrown) }
                    if read > remaining {
                        throw RuntimeThrownHandle(runtimeAllocateIOException(message: "Invalid input stream read count"))
                    }
                    if read <= 0 { return copied == 0 ? read : copied }
                    copied += read
                } else {
                    if position >= end { try refill() }
                    guard position < end, let scratch else { return copied == 0 ? -1 : copied }
                    let amount = min(remaining, end - position)
                    for index in 0..<amount {
                        let byte = Int(Int8(truncatingIfNeeded: scratch[position + index]))
                        if let array { array[offset + copied + index] = byte }
                        else { list?[offset + copied + index] = byte }
                    }
                    position += amount
                    copied += amount
                }
                if copied < count {
                    var thrown = 0
                    let downstreamAvailable = __kk_input_stream_available_throwing(upstream, &thrown)
                    if thrown != 0 { throw RuntimeThrownHandle(thrown) }
                    if downstreamAvailable <= 0 { break }
                }
            }
            return copied
        }
    }

    func availableChecked() throws -> Int {
        try synchronized {
            let (upstream, _) = try open()
            var thrown = 0
            let available = __kk_input_stream_available_throwing(upstream, &thrown)
            if thrown != 0 { throw RuntimeThrownHandle(thrown) }
            return min(Int(Int32.max) - (end - position), max(0, available)) + end - position
        }
    }

    override func available() -> Int {
        pending = 0
        do { return try availableChecked() }
        catch let error as RuntimeThrownHandle { pending = error.handle; return 0 }
        catch { pending = runtimeAllocateIOException(message: error.localizedDescription); return 0 }
    }

    func skipChecked(_ requested: Int) throws -> Int {
        try synchronized {
            let (upstream, _) = try open()
            if requested <= 0 { return 0 }
            if position >= end {
                if markPosition == nil {
                    var thrown = 0
                    let skipped = __kk_input_stream_skip(upstream, requested, &thrown)
                    if thrown != 0 { throw RuntimeThrownHandle(thrown) }
                    return skipped
                }
                try refill()
            }
            let amount = min(requested, end - position)
            position += amount
            return amount
        }
    }

    override func skip(_ count: Int) -> Int {
        pending = 0
        do { return try skipChecked(count) }
        catch let error as RuntimeThrownHandle { pending = error.handle; return 0 }
        catch { pending = runtimeAllocateIOException(message: error.localizedDescription); return 0 }
    }

    func mark(readLimit: Int) {
        synchronized {
            markPosition = position
            markLimit = readLimit
        }
    }

    override func mark() { mark(readLimit: 0) }
    override func markSupported() -> Bool { true }

    func resetChecked() throws {
        try synchronized {
            _ = try open()
            guard let mark = markPosition else {
                throw RuntimeThrownHandle(runtimeAllocateIOException(message: "Resetting to invalid mark"))
            }
            position = mark
        }
    }

    override func reset() -> Bool {
        do { try resetChecked(); return true } catch { return false }
    }

    override func readAllBytes() -> [Int] {
        var values: [Int] = []
        while true {
            let byte = readByte()
            if byte < 0 { return values }
            values.append(Int(Int8(truncatingIfNeeded: byte)))
        }
    }

    func closeChecked() throws {
        try synchronized {
            guard let upstreamRaw else { return }
            let pin = kk_pin_object(upstreamRaw)
            defer { _ = kk_unpin_object(pin) }
            self.upstreamRaw = nil
            scratch = nil
            scratchRaw = 0
            position = 0
            end = 0
            markPosition = nil
            var thrown = 0
            _ = __kk_input_stream_close_throwing(upstreamRaw, &thrown)
            if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        }
    }

    override func close() { try? closeChecked() }
}

func runtimeBufferedInputStreamBox(from raw: Int) -> RuntimeBufferedInputStreamBox? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: RuntimeBufferedInputStreamBox.self)
}
