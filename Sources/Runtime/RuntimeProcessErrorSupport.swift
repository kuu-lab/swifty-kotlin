import Foundation
import RuntimeABI

public struct RuntimeThrownHandle: Error, Sendable {
    public let handle: Int
    public init(_ handle: Int) {
        self.handle = handle
    }
}

@inline(__always)
public func runtimeThrowingBridge<R: BinaryInteger>(
    _ outThrown: UnsafeMutablePointer<Int>?,
    defaultOnFailure: R = 0,
    _ body: () throws -> R
) -> R {
    runtimeBridgeRun(outThrown, defaultOnFailure: defaultOnFailure, body)
}

@inline(__always)
public func runtimeThrowingBridge(
    _ outThrown: UnsafeMutablePointer<Int>?,
    _ body: () throws -> Void
) {
    _ = runtimeBridgeRun(outThrown, defaultOnFailure: 0) {
        try body()
        return 0
    }
}

/// Value-returning variant for bridges whose result is not a `BinaryInteger`
/// (pointers, optionals, tuples, `Bool`, ...). `defaultOnFailure` is required
/// so integer call sites keep resolving to the `BinaryInteger` overload.
@inline(__always)
public func runtimeThrowingBridge<R>(
    _ outThrown: UnsafeMutablePointer<Int>?,
    defaultOnFailure: R,
    _ body: () throws -> R
) -> R {
    runtimeBridgeRun(outThrown, defaultOnFailure: defaultOnFailure, body)
}

@inline(__always)
func runtimeBridgeRun<R>(
    _ outThrown: UnsafeMutablePointer<Int>?,
    defaultOnFailure: R,
    _ body: () throws -> R
) -> R {
    outThrown?.pointee = 0
    do {
        return try body()
    } catch let thrown as RuntimeThrownHandle {
        runtimeSetThrown(outThrown, thrown.handle)
        return defaultOnFailure
    } catch {
        runtimeSetThrown(outThrown, runtimeAllocateException(message: String(describing: error)))
        return defaultOnFailure
    }
}

final class RuntimeByteArrayOutputStreamSink: RuntimeOutputStreamSink {
    private(set) var bytes = Data()
    init(capacity: Int) { bytes.reserveCapacity(capacity) }
    func write(_ data: Data) { bytes.append(data) }
    func flush() {}
    func close() {}
    func reset() { bytes.removeAll(keepingCapacity: true) }
}

private func byteArrayOutput(_ raw: Int) -> RuntimeByteArrayOutputStreamSink {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw),
          let stream = tryCast(pointer, to: RuntimeOutputStreamBox.self),
          let sink = stream.byteArraySink else { fatalError("KSwiftK panic: invalid ByteArrayOutputStream handle") }
    return sink
}

@_cdecl("__kk_bytearray_output_stream_new_default")
public func __kk_bytearray_output_stream_new_default() -> Int {
    runtimeRegisterIoStream(RuntimeOutputStreamBox(sink: RuntimeByteArrayOutputStreamSink(capacity: 32)), fqName: "java.io.ByteArrayOutputStream", input: false)
}

@_cdecl("__kk_bytearray_output_stream_new")
public func __kk_bytearray_output_stream_new(_ capacity: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard capacity >= 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Negative initial size: \(capacity)"))
        }
        return runtimeRegisterIoStream(RuntimeOutputStreamBox(sink: RuntimeByteArrayOutputStreamSink(capacity: capacity)), fqName: "java.io.ByteArrayOutputStream", input: false)
    }
}

@_cdecl("__kk_bytearray_output_stream_to_byte_array")
public func __kk_bytearray_output_stream_to_byte_array(_ stream: Int) -> Int {
    runtimeMakeArrayRaw(byteArrayOutput(stream).bytes.map { Int(Int8(bitPattern: $0)) })
}

@_cdecl("__kk_bytearray_output_stream_reset")
public func __kk_bytearray_output_stream_reset(_ stream: Int) -> Int { byteArrayOutput(stream).reset(); return 0 }

@_cdecl("__kk_bytearray_output_stream_size")
public func __kk_bytearray_output_stream_size(_ stream: Int) -> Int { byteArrayOutput(stream).bytes.count }

@_cdecl("__kk_bytearray_output_stream_to_string")
public func __kk_bytearray_output_stream_to_string(_ stream: Int) -> Int {
    // The internal description needs a byte snapshot, not a registered
    // Kotlin ByteArray handle. Keep the Java UTF-8 replacement decoder.
    let bytes = Array(byteArrayOutput(stream).bytes)
    return runtimeMakeStringRaw(KotlinStringSurrogateEncoding.encode(runtimeDecodeJavaCharsetUTF8(bytes)))
}

struct RuntimeLogicalStackTraceFrame: Equatable, Sendable {
    // Generated code passes pointers to compiler-emitted static C strings, so
    // the names stay as raw addresses and are decoded only when a trace is
    // materialized (exception paths).  Every Kotlin call enters and exits a
    // frame; allocating three Strings per call dominated profile time.
    var classNameRaw: Int
    var methodNameRaw: Int
    var fileNameRaw: Int
    var line: Int

    var className: String { runtimeStackTraceCString(classNameRaw) }
    var methodName: String { runtimeStackTraceCString(methodNameRaw) }
    var fileName: String { runtimeStackTraceCString(fileNameRaw) }
}

private func runtimeStackTraceCString(_ address: Int) -> String {
    guard let pointer = UnsafePointer<CChar>(bitPattern: UInt(bitPattern: address)) else {
        return ""
    }
    return String(cString: pointer)
}

// Generated code keeps its stack-trace entry in its GC shadow frame
// (kk_gc_frame_enter_traced). These entry points serve code compiled with the
// older protocol; their entries are interleaved with frame-owned ones by
// runtimeCurrentLogicalStackTrace.
@_cdecl("kk_runtime_stack_trace_enter")
public func kk_runtime_stack_trace_enter(
    _ classNameRaw: Int,
    _ methodNameRaw: Int,
    _ fileNameRaw: Int,
    _ line: Int
) -> Int {
    let cache = runtimeGCThreadFrameCache()
    cache.legacyStackTrace.append((
        frame: RuntimeLogicalStackTraceFrame(
            classNameRaw: classNameRaw,
            methodNameRaw: methodNameRaw,
            fileNameRaw: fileNameRaw,
            line: max(0, line)
        ),
        tracedFramesBelow: cache.shadowStack?.tracedFrameCount ?? 0
    ))
    return 0
}

@_cdecl("kk_runtime_stack_trace_set_location")
public func kk_runtime_stack_trace_set_location(_ fileNameRaw: Int, _ line: Int) -> Int {
    let cache = runtimeGCThreadFrameCache()
    let tracedFrames = cache.shadowStack?.tracedFrameCount ?? 0
    if let last = cache.legacyStackTrace.indices.last,
       cache.legacyStackTrace[last].tracedFramesBelow >= tracedFrames
    {
        cache.legacyStackTrace[last].frame.fileNameRaw = fileNameRaw
        cache.legacyStackTrace[last].frame.line = max(0, line)
    } else if let frame = cache.shadowStack?.topTracedFrame {
        frame.stackTrace.fileNameRaw = fileNameRaw
        frame.stackTrace.line = max(0, line)
    }
    return 0
}

@_cdecl("kk_runtime_stack_trace_exit")
public func kk_runtime_stack_trace_exit() -> Int {
    _ = runtimeGCThreadFrameCache().legacyStackTrace.popLast()
    return 0
}

func runtimeCurrentLogicalStackTrace() -> [RuntimeLogicalStackTraceFrame] {
    let cache = runtimeGCThreadFrameCache()
    let owned = cache.shadowStack.map { stack in
        stack.frames.compactMap { $0.stackTrace.classNameRaw != 0 ? $0.stackTrace : nil }
    } ?? []
    var outermostFirst: [RuntimeLogicalStackTraceFrame] = []
    outermostFirst.reserveCapacity(owned.count + cache.legacyStackTrace.count)
    var nextOwned = 0
    for entry in cache.legacyStackTrace {
        let below = min(entry.tracedFramesBelow, owned.count)
        while nextOwned < below {
            outermostFirst.append(owned[nextOwned])
            nextOwned += 1
        }
        outermostFirst.append(entry.frame)
    }
    outermostFirst.append(contentsOf: owned[nextOwned...])
    return Array(outermostFirst.reversed().drop(while: { $0.methodName == "<init>" }))
}

func runtimeThrowableStackTraceLines(_ frames: [RuntimeLogicalStackTraceFrame]) -> [String] {
    frames.map { frame in
        let location: String
        if frame.fileName.isEmpty || frame.fileName == "Unknown Source" {
            location = "Unknown Source"
        } else if frame.line > 0 {
            location = "\(frame.fileName):\(frame.line)"
        } else {
            location = frame.fileName
        }
        return "\tat \(frame.className).\(frame.methodName)(\(location))"
    }
}

@_cdecl("__kk_synchronized")
public func __kk_synchronized(_ lock: Int, _ fnPtr: Int, _ closureRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let nsLock = runtimeAcquireLock(for: lock)
        defer { runtimeReleaseLock(for: lock, lock: nsLock) }

        var thrown = 0
        let result = runtimeInvokeClosureThunk(fnPtr: fnPtr, closureRaw: closureRaw, outThrown: &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            return 0
        }
        return result
    }
}

private let runtimeLockStorage = NSLock()
private struct RuntimeLockEntry {
    let lock: NSRecursiveLock
    var users: Int
}

private nonisolated(unsafe) var runtimeLocks: [Int: RuntimeLockEntry] = [:]

func runtimeAcquireLock(for key: Int) -> NSRecursiveLock {
    runtimeLockStorage.lock()
    let lock: NSRecursiveLock
    if var entry = runtimeLocks[key] {
        entry.users += 1
        lock = entry.lock
        runtimeLocks[key] = entry
    } else {
        let newEntry = RuntimeLockEntry(lock: NSRecursiveLock(), users: 1)
        lock = newEntry.lock
        runtimeLocks[key] = newEntry
    }
    runtimeLockStorage.unlock()
    lock.lock()
    return lock
}

func runtimeReleaseLock(for key: Int, lock: NSRecursiveLock) {
    lock.unlock()
    runtimeLockStorage.lock()
    guard var entry = runtimeLocks[key], entry.lock === lock else {
        runtimeLockStorage.unlock()
        return
    }
    entry.users -= 1
    if entry.users == 0 {
        runtimeLocks.removeValue(forKey: key)
    } else {
        runtimeLocks[key] = entry
    }
    runtimeLockStorage.unlock()
}


@_cdecl("__kk_lazy_sync_lock")
public func __kk_lazy_sync_lock(_ handle: Int) -> Int {
    _ = runtimeAcquireLock(for: handle)
    return 0
}

@_cdecl("__kk_lazy_sync_unlock")
public func __kk_lazy_sync_unlock(_ handle: Int) -> Int {
    runtimeLockStorage.lock()
    let lock = runtimeLocks[handle]?.lock
    runtimeLockStorage.unlock()
    if let lock {
        runtimeReleaseLock(for: handle, lock: lock)
    }
    return 0
}

func runtimeMakeProcessArgumentArray(count: Int, argumentAt: (Int) -> String) -> Int {
    let box = RuntimeArrayBox(length: count)
    box.installComponentTypeIfAbsent(__kk_array_component_type(2, 0))
    for index in 0..<count {
        let text = argumentAt(index)
        box[index] = registerRuntimeObject(RuntimeStringBox(KotlinStringSurrogateEncoding.encode(text)))
    }
    let raw = registerRuntimeObject(box)
    runtimeRegisterArrayType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.Array"))
    return raw
}

@_cdecl("__kk_process_args_from_argv")
public func __kk_process_args_from_argv(_ argc: Int32, _ argvRaw: UnsafeRawPointer?) -> Int {
    guard argc > 1, let argvRaw else {
        return runtimeMakeProcessArgumentArray(count: 0) { _ in "" }
    }
    let argv = argvRaw.assumingMemoryBound(to: UnsafePointer<UInt8>?.self)
    return runtimeMakeProcessArgumentArray(count: Int(argc) - 1) { index in
        argv[index + 1].map { String(decodingCString: $0, as: UTF8.self) } ?? ""
    }
}
