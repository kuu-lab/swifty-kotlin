import Foundation
import RuntimeABI
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
#if canImport(CoreGraphics)
import CoreGraphics
#endif

protocol RuntimeInputStreamThrowableCarrier {
    var pendingReadThrowable: Int { get }
}

private final class RuntimeURLConnectionBox {
    let spec: String
    var method = "GET"
    var doOutput = false
    var bodyBuffer = Data()
    var connected = false
    var responseCode = -1
    var responseMessage: String?
    var headerFields: [(String, [String])] = []
    var bodyData = Data()

    init(spec: String) {
        self.spec = spec
    }
}

private func javaNetURLConnection(_ raw: Int) -> RuntimeURLConnectionBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeURLConnectionBox.self)
}

private func javaNetFilePath(from spec: String) -> String? {
    guard spec.lowercased().hasPrefix("file:") else { return nil }
    var rest = String(spec.dropFirst(5))
    if rest.hasPrefix("//") {
        rest = String(rest.dropFirst(2))
        if let slash = rest.firstIndex(of: "/") {
            rest = String(rest[slash...])
        } else {
            rest = ""
        }
    }
    let fragmentSplit = rest.split(separator: "#", maxSplits: 1)
    rest = String(fragmentSplit.first ?? "")
    let querySplit = rest.split(separator: "?", maxSplits: 1)
    rest = String(querySplit.first ?? "")
    return rest.removingPercentEncoding ?? rest
}

private func javaNetBodyLimitError(_ subject: String) -> NSError {
    NSError(
        domain: "RuntimeNetwork", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "\(subject) body size exceeds limit of \(defaultMaxResponseBodyBytes) bytes"]
    )
}

private func javaNetReadRegularFile(_ path: String) throws -> Data {
    func nonRegularFileError() -> NSError {
        NSError(
            domain: "RuntimeNetwork", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "File URL requires a regular file"]
        )
    }

    // A POSIX path containing NUL must not be silently truncated by open/stat.
    guard !path.utf8.contains(0) else { throw nonRegularFileError() }
    var pathInfo = stat()
    guard path.withCString({ stat($0, &pathInfo) }) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
    guard (pathInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
        throw nonRegularFileError()
    }

    // Follow regular-file symlinks as before, but never block on a substituted
    // FIFO and verify the actual opened descriptor before reading it.
    let fd = path.withCString { open($0, O_RDONLY | O_NONBLOCK | O_CLOEXEC) }
    guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
        throw nonRegularFileError()
    }

    let limit = defaultMaxResponseBodyBytes
    guard info.st_size >= 0, UInt64(info.st_size) <= UInt64(limit) else {
        throw javaNetBodyLimitError("File URL")
    }

    var bytes = Data()
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    while true {
        let remaining = limit - bytes.count
        // At the exact limit, probe one byte for EOF without appending it.
        // Subtraction avoids overflow even when the configured limit is Int.max.
        let requested = remaining == 0 ? 1 : min(remaining, buffer.count)
        let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, requested) }
        if count < 0 {
            let error = errno
            if error == EINTR { continue }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(error))
        }
        if count == 0 { return bytes }
        guard count <= remaining else { throw javaNetBodyLimitError("File URL") }
        bytes.append(contentsOf: buffer.prefix(count))
    }
}

private func javaNetPerformConnect(
    _ box: RuntimeURLConnectionBox,
    headers: [(String, String)],
    followRedirects: Bool,
    connectTimeoutMs: Int,
    readTimeoutMs: Int,
    outThrown: UnsafeMutablePointer<Int>?
) -> Bool {
    outThrown?.pointee = 0
    let spec = box.spec
    let timeout = max(connectTimeoutMs, readTimeoutMs)
    let timeoutSeconds = timeout > 0 ? TimeInterval(timeout) / 1000.0 : 60.0

    if let path = javaNetFilePath(from: spec) {
        guard FileManager.default.fileExists(atPath: path) else {
            outThrown?.pointee = runtimeAllocateIOException(message: "\(path) (No such file or directory)")
            return false
        }
        do {
            box.bodyData = try javaNetReadRegularFile(path)
        } catch {
            outThrown?.pointee = runtimeAllocateIOException(message: error.localizedDescription)
            return false
        }
        box.responseCode = -1
        box.responseMessage = nil
        var headers: [(String, [String])] = []
        headers.append(("content-length", ["\(box.bodyData.count)"]))
        box.headerFields = headers
        box.connected = true
        return true
    }

    guard let url = Foundation.URL(string: spec) else {
        outThrown?.pointee = runtimeAllocateJavaNetExceptionShared(
            "java.net.MalformedURLException", "MalformedURLException", ["java.io.IOException"], spec)
        return false
    }

    var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
    request.httpMethod = box.method
    for (name, value) in headers {
        request.setValue(value, forHTTPHeaderField: name)
    }
    if box.doOutput && !box.bodyBuffer.isEmpty {
        request.httpBody = box.bodyBuffer
    }

    let delegate = RuntimeHTTPSessionDelegate(
        followRedirects: followRedirects, trustedRedirectOrigins: [],
        maxResponseBodyBytes: defaultMaxResponseBodyBytes, captureBytes: true
    )
    let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let task = session.dataTask(with: request)
    task.resume()
    guard let response = delegate.waitForBytes(until: .now() + timeoutSeconds + 5) else {
        task.cancel()
        outThrown?.pointee = javaNetSocketTimeout()
        return false
    }

    if let error = response.error {
        let nsError = error as NSError
        if nsError.code == NSURLErrorTimedOut {
            outThrown?.pointee = javaNetSocketTimeout()
        } else if nsError.code == NSURLErrorCannotFindHost || nsError.code == NSURLErrorDNSLookupFailed {
            outThrown?.pointee = runtimeAllocateJavaNetExceptionShared(
            "java.net.UnknownHostException", "UnknownHostException",
            ["java.io.IOException"], url.host ?? spec)
        } else {
            outThrown?.pointee = runtimeAllocateJavaNetExceptionShared(
            "java.net.SocketException", "SocketException",
            ["java.io.IOException"], error.localizedDescription)
        }
        return false
    }
    guard let httpResponse = response.response else {
        outThrown?.pointee = runtimeAllocateIOException(message: "No HTTP response")
        return false
    }
    box.responseCode = httpResponse.statusCode
    box.responseMessage = HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
    var responseHeaders: [(String, [String])] = []
    for (key, value) in httpResponse.allHeaderFields {
        guard let name = key as? String else { continue }
        if let values = value as? [String] {
            responseHeaders.append((name, values))
        } else {
            responseHeaders.append((name, ["\(value)"]))
        }
    }
    responseHeaders.sort { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    box.headerFields = responseHeaders
    box.bodyData = response.body
    box.connected = true
    return true
}

private func javaNetSocketTimeout() -> Int {
    runtimeAllocateJavaNetExceptionShared(
        "java.net.SocketTimeoutException", "SocketTimeoutException",
        ["java.io.InterruptedIOException", "java.io.IOException"], "connect timed out"
    )
}

// Shared byte-level HTTP field validation for URLConnection and HTTP client requests.
func runtimeHTTPHeaderIsValid(name: String, value: String) -> Bool {
    let namePunctuation = Set("!#$%&'*+-.^_`|~".utf8)
    return !name.isEmpty
        && name.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                || namePunctuation.contains($0)
        })
        && value.utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) })
}

func javaNetRequestHeaders(_ elements: [Int]) -> [(String, String)]? {
    guard elements.count.isMultiple(of: 2) else { return nil }
    var headers: [(String, String)] = []
    for index in stride(from: 0, to: elements.count, by: 2) {
        guard let name = javaNetString(elements[index]),
              let value = javaNetString(elements[index + 1]),
              runtimeHTTPHeaderIsValid(name: name, value: value)
        else { return nil }
        headers.append((name, value))
    }
    return headers
}

@_cdecl("__kk_net_url_open_stream")
public func __kk_net_url_open_stream(_ specRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let spec = javaNetString(specRaw) ?? ""
        let box = RuntimeURLConnectionBox(spec: spec)
        guard javaNetPerformConnect(
            box, headers: [], followRedirects: true,
            connectTimeoutMs: 0, readTimeoutMs: 0, outThrown: outThrown
        ) else {
            return 0
        }
        return runtimeRegisterIoStream(
            RuntimeInputStreamBox(data: box.bodyData),
            fqName: "java.io.InputStream", input: true
        )
    }
}

@_cdecl("__kk_net_url_connection_new")
public func __kk_net_url_connection_new(_ specRaw: Int) -> Int {
    let spec = javaNetString(specRaw) ?? ""
    return registerRuntimeObject(RuntimeURLConnectionBox(spec: spec))
}

@_cdecl("__kk_net_url_connection_set_method")
public func __kk_net_url_connection_set_method(_ boxRaw: Int, _ methodRaw: Int) {
    guard let box = javaNetURLConnection(boxRaw) else { return }
    box.method = javaNetString(methodRaw) ?? "GET"
}

@_cdecl("__kk_net_url_connection_set_do_output")
public func __kk_net_url_connection_set_do_output(_ boxRaw: Int, _ value: Int) {
    javaNetURLConnection(boxRaw)?.doOutput = value != 0
}

@_cdecl("__kk_net_url_connection_connect")
public func __kk_net_url_connection_connect(
    _ boxRaw: Int, _ headersRaw: Int, _ connectTimeoutMs: Int, _ readTimeoutMs: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) {
    runtimeThrowingBridge(outThrown) {
        guard let box = javaNetURLConnection(boxRaw) else { return }
        guard javaNetString(headersRaw) == "" else {
            outThrown?.pointee = runtimeAllocateIOException(message: "URLConnection headers require a current runtime binding")
            return
        }
        _ = javaNetPerformConnect(box, headers: [], followRedirects: true,
                                  connectTimeoutMs: connectTimeoutMs, readTimeoutMs: readTimeoutMs, outThrown: outThrown)
    }
}

@_cdecl("__kk_net_url_connection_connect_with_headers")
public func __kk_net_url_connection_connect_with_headers(
    _ boxRaw: Int, _ headersRaw: Int, _ followRedirects: Int, _ connectTimeoutMs: Int, _ readTimeoutMs: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) {
    runtimeThrowingBridge(outThrown) {
        guard let box = javaNetURLConnection(boxRaw) else { return }
        guard let elements = runtimeArrayBox(from: headersRaw)?.elements,
              let headers = javaNetRequestHeaders(elements)
        else {
            outThrown?.pointee = runtimeAllocateIOException(message: "Invalid HTTP request header")
            return
        }
        _ = javaNetPerformConnect(box, headers: headers, followRedirects: followRedirects != 0,
                                  connectTimeoutMs: connectTimeoutMs, readTimeoutMs: readTimeoutMs, outThrown: outThrown)
    }
}

@_cdecl("__kk_net_url_connection_input_stream")
public func __kk_net_url_connection_input_stream(_ boxRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let box = javaNetURLConnection(boxRaw), box.connected else {
            outThrown?.pointee = runtimeAllocateIOException(message: "not connected")
            return 0
        }
        return runtimeRegisterIoStream(
            RuntimeInputStreamBox(data: box.bodyData),
            fqName: "java.io.InputStream", input: true
        )
    }
}

private final class RuntimeURLConnectionBodySink: RuntimeOutputStreamSink {
    let box: RuntimeURLConnectionBox

    init(box: RuntimeURLConnectionBox) {
        self.box = box
    }

    func write(_ data: Data) throws {
        let limit = defaultMaxResponseBodyBytes
        guard box.bodyBuffer.count <= limit, data.count <= limit - box.bodyBuffer.count else {
            throw javaNetBodyLimitError("URLConnection request")
        }
        box.bodyBuffer.append(data)
    }

    func flush() throws {}
    func close() {}
}

@_cdecl("__kk_net_url_connection_output_stream")
public func __kk_net_url_connection_output_stream(_ boxRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let box = javaNetURLConnection(boxRaw) else {
            outThrown?.pointee = runtimeAllocateIOException(message: "invalid connection")
            return 0
        }
        return runtimeRegisterIoStream(
            RuntimeOutputStreamBox(sink: RuntimeURLConnectionBodySink(box: box)),
            fqName: "java.io.OutputStream", input: false
        )
    }
}

@_cdecl("__kk_net_url_connection_body_text")
public func __kk_net_url_connection_body_text(_ boxRaw: Int) -> Int {
    guard let box = javaNetURLConnection(boxRaw) else { return runtimeNullSentinelInt }
    return runtimeMakeUTF8StringRaw(String(decoding: box.bodyData, as: UTF8.self))
}

@_cdecl("__kk_net_url_connection_header")
public func __kk_net_url_connection_header(_ boxRaw: Int, _ nameRaw: Int) -> Int {
    guard let box = javaNetURLConnection(boxRaw) else { return runtimeNullSentinelInt }
    let name = (javaNetString(nameRaw) ?? "").lowercased()
    guard let value = box.headerFields.first(where: { $0.0.lowercased() == name })?.1.first else {
        return runtimeNullSentinelInt
    }
    return runtimeMakeUTF8StringRaw(value)
}

@_cdecl("__kk_net_url_connection_header_long")
public func __kk_net_url_connection_header_long(_ boxRaw: Int, _ nameRaw: Int) -> Int {
    guard let box = javaNetURLConnection(boxRaw) else { return 0 }
    let name = (javaNetString(nameRaw) ?? "").lowercased()
    guard let value = box.headerFields.first(where: { $0.0.lowercased() == name })?.1.first,
          let parsed = Int(value.trimmingCharacters(in: .whitespaces))
    else { return 0 }
    return parsed
}

@_cdecl("__kk_net_url_connection_header_at")
public func __kk_net_url_connection_header_at(_ boxRaw: Int, _ index: Int) -> Int {
    guard let box = javaNetURLConnection(boxRaw), index >= 0, index < box.headerFields.count,
          let value = box.headerFields[index].1.first
    else { return runtimeNullSentinelInt }
    return runtimeMakeUTF8StringRaw(value)
}

@_cdecl("__kk_net_url_connection_header_key_at")
public func __kk_net_url_connection_header_key_at(_ boxRaw: Int, _ index: Int) -> Int {
    guard let box = javaNetURLConnection(boxRaw), index >= 0, index < box.headerFields.count else {
        return runtimeNullSentinelInt
    }
    return runtimeMakeUTF8StringRaw(box.headerFields[index].0)
}

@_cdecl("__kk_net_url_connection_headers_map")
public func __kk_net_url_connection_headers_map(_ boxRaw: Int) -> Int {
    guard let box = javaNetURLConnection(boxRaw) else { return runtimeMakeUTF8StringRaw("") }
    let serialized = box.headerFields.map { name, values in
        values.map { "\(name)\u{1}\($0)" }.joined(separator: "\u{2}")
    }.joined(separator: "\u{2}")
    return runtimeMakeUTF8StringRaw(serialized)
}

@_cdecl("__kk_net_url_connection_response_code")
public func __kk_net_url_connection_response_code(_ boxRaw: Int) -> Int {
    javaNetURLConnection(boxRaw)?.responseCode ?? -1
}

@_cdecl("__kk_net_url_connection_response_message")
public func __kk_net_url_connection_response_message(_ boxRaw: Int) -> Int {
    guard let message = javaNetURLConnection(boxRaw)?.responseMessage else { return runtimeNullSentinelInt }
    return runtimeMakeUTF8StringRaw(message)
}

@_cdecl("__kk_net_url_connection_disconnect")
public func __kk_net_url_connection_disconnect(_ boxRaw: Int) {
    javaNetURLConnection(boxRaw)?.connected = false
}

private func runtimeIsHeadless() -> Bool {
    if let env = ProcessInfo.processInfo.environment["KSWIFTK_HEADLESS"] {
        return env == "1" || env.lowercased() == "true"
    }
    #if canImport(CoreGraphics)
    return CGMainDisplayID() == 0
    #else
    return true
    #endif
}

@_cdecl("__kk_awt_is_headless")
public func __kk_awt_is_headless() -> Int {
    runtimeIsHeadless() ? 1 : 0
}

@_cdecl("__kk_awt_pointer_location")
public func __kk_awt_pointer_location(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if runtimeIsHeadless() {
            outThrown?.pointee = runtimeAllocateJavaNetExceptionShared(
                "java.awt.HeadlessException", "HeadlessException",
                ["java.lang.UnsupportedOperationException", "kotlin.UnsupportedOperationException",
                 "kotlin.RuntimeException"], nil)
            return 0
        }
        #if canImport(CoreGraphics)
        let point = CGEvent(source: nil)?.location ?? .zero
        let x = UInt64(UInt32(truncatingIfNeeded: Int64(bitPattern: UInt64(Int(point.x)))))
        let y = UInt64(UInt32(truncatingIfNeeded: Int64(bitPattern: UInt64(Int(point.y)))))
        return Int(x << 32 | y)
        #else
        return 0
        #endif
    }
}
