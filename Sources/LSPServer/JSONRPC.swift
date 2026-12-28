import CompilerCore
import Foundation

/// `readChunk()` blocks until at least one byte is available and returns an
/// empty `Data` to signal end of stream.
public protocol ByteInputStream: AnyObject {
    func readChunk() -> Data
}

public protocol ByteOutputStream: AnyObject {
    func write(_ data: Data)
}

public final class StandardInputStream: ByteInputStream {
    private let handle: FileHandle

    public init(handle: FileHandle = .standardInput) {
        self.handle = handle
    }

    public func readChunk() -> Data {
        handle.availableData
    }
}

public final class StandardOutputStream: ByteOutputStream {
    private let handle: FileHandle
    private let lock = NSLock()

    public init(handle: FileHandle = .standardOutput) {
        self.handle = handle
    }

    public func write(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        handle.write(data)
    }
}

public final class JSONRPCConnection {
    public static let defaultMaxBodyBytes = 32 * 1024 * 1024

    public static let defaultMaxHeaderBytes = 64 * 1024

    private static let headerTerminator = Data([13, 10, 13, 10])

    private let input: ByteInputStream
    private let output: ByteOutputStream
    private let sendLock = NSLock()
    private var buffer = Data()
    private let maxBodyBytes: Int
    private let maxHeaderBytes: Int

    public init(
        input: ByteInputStream,
        output: ByteOutputStream,
        maxBodyBytes: Int = JSONRPCConnection.defaultMaxBodyBytes,
        maxHeaderBytes: Int = JSONRPCConnection.defaultMaxHeaderBytes
    ) {
        self.input = input
        self.output = output
        self.maxBodyBytes = maxBodyBytes
        self.maxHeaderBytes = maxHeaderBytes
    }

    /// Returns `nil` at end of stream. Malformed frames are skipped.
    public func receive() -> [String: Any]? {
        var pendingBody: (bodyStart: Int, contentLength: Int, totalNeeded: Int)?
        while true {
            if let pending = pendingBody {
                while buffer.count < pending.totalNeeded {
                    if !readMore() { return nil }
                }
                pendingBody = nil
                if let message = consumeFrameBody(
                    bodyStart: pending.bodyStart,
                    contentLength: pending.contentLength,
                    totalNeeded: pending.totalNeeded
                ) {
                    return message
                }
                continue
            }

            guard let plan = LeanJSONRPCFrame.plan(
                for: buffer, maxBodyBytes: maxBodyBytes, maxHeaderBytes: maxHeaderBytes
            ) else {
                return nil
            }

            switch plan {
            case .needMoreHeader:
                // The Lean plan established that no terminator is present and
                // the current header is within its limit. Only newly possible
                // matches (including the last three previous bytes) can change
                // that decision. Lean still owns every completed/oversized plan.
                var previousCount = buffer.count
                while true {
                    if !readMore() { return nil }
                    let searchStart = buffer.startIndex + max(0, previousCount - 3)
                    if buffer.count > maxHeaderBytes ||
                        buffer.range(of: Self.headerTerminator, in: searchStart ..< buffer.endIndex) != nil
                    {
                        break
                    }
                    previousCount = buffer.count
                }
            case .terminate(let reason):
                if reason == 1 {
                    buffer.removeAll(keepingCapacity: false)
                }
                return nil
            case .dropHeader(let byteCount):
                buffer = Data(buffer.dropFirst(byteCount))
            case .discardFrame(let headerBytes, let bodyBytes):
                if !discard(headerBytes) { return nil }
                if !discard(bodyBytes) { return nil }
            case .needBody(let totalNeeded, let bodyStart, let contentLength):
                pendingBody = (bodyStart, contentLength, totalNeeded)
            case .consumeFrame(let bodyStart, let contentLength, let totalNeeded):
                if let message = consumeFrameBody(
                    bodyStart: bodyStart,
                    contentLength: contentLength,
                    totalNeeded: totalNeeded
                ) {
                    return message
                }
            }
        }
    }

    private func consumeFrameBody(bodyStart: Int, contentLength: Int, totalNeeded: Int) -> [String: Any]? {
        let bodyData = Data(buffer.dropFirst(bodyStart).prefix(contentLength))
        buffer = Data(buffer.dropFirst(totalNeeded))

        guard let object = try? JSONSerialization.jsonObject(with: bodyData),
              let dict = object as? [String: Any]
        else {
            return nil
        }
        return dict
    }

    public func send(_ message: [String: Any]) {
        guard let body = try? JSONSerialization.data(
            withJSONObject: message,
            options: [.sortedKeys]
        ) else {
            return
        }
        var framed = Data("Content-Length: \(body.count)\r\n\r\n".utf8)
        framed.append(body)

        sendLock.lock()
        defer { sendLock.unlock() }
        output.write(framed)
    }

    private func readMore() -> Bool {
        let chunk = input.readChunk()
        if chunk.isEmpty { return false }
        buffer.append(chunk)
        return true
    }

    private func discard(_ count: Int) -> Bool {
        var remaining = count
        while remaining > 0 {
            if buffer.isEmpty {
                if !readMore() { return false }
                continue
            }

            let toDrop = min(remaining, buffer.count)
            buffer.removeFirst(toDrop)
            remaining -= toDrop
        }
        return true
    }
}

public enum JSONCoding {
    public static func toObject(_ value: some Encodable) -> Any? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    public static func decode<T: Decodable>(_ type: T.Type, from object: Any) -> T? {
        guard let data = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.fragmentsAllowed]
        ) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }
}
