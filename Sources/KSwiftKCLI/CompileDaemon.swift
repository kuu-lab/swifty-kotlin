import Foundation
import Dispatch
import CompilerCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

struct CompileDaemonRequest: Codable {
    let arguments: [String]
    let workingDirectory: String
    let environmentDigest: String

    enum CodingKeys: String, CodingKey {
        case arguments = "compilerArguments"
        case workingDirectory, environmentDigest
    }
}

struct CompileDaemonReply: Codable {
    let result: CompileDaemonResponse?
}

struct CompileDaemonResponse: Codable, Equatable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

private enum CompileDaemonSocket {
    static var defaultPath: String {
        if let configured = ProcessInfo.processInfo.environment["KSWIFTK_DAEMON_SOCKET"], !configured.isEmpty {
            return configured
        }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".cache/kswiftk/kswiftc-daemon.sock")
            .path
    }

    static func create() -> Int32 {
        let descriptor: Int32
        #if os(Linux)
        descriptor = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #else
        descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        #endif
        if descriptor >= 0 {
            DarwinOrGlibc.preventBrokenPipeSignal(descriptor)
        }
        return descriptor
    }

    static func bind(_ descriptor: Int32, path: String) throws {
        let result = try withAddress(path: path) { address, length in
            DarwinOrGlibc.bind(descriptor, address, length)
        }
        guard result == 0 else { throw socketError("bind", path: path) }
    }

    static func connect(_ descriptor: Int32, path: String) throws {
        let result = try withAddress(path: path) { address, length in
            DarwinOrGlibc.connect(descriptor, address, length)
        }
        guard result == 0 else { throw socketError("connect", path: path) }
    }

    static func isListening(_ descriptor: Int32, path: String) throws -> Bool {
        let result = try withAddress(path: path) { address, length in
            DarwinOrGlibc.connect(descriptor, address, length)
        }
        if result == 0 { return true }
        let errorCode = errno
        guard errorCode == ECONNREFUSED || errorCode == ENOENT else {
            throw socketError("connect", path: path, errorCode: errorCode)
        }
        return false
    }

    static func configureAcceptedClient(_ descriptor: Int32, timeoutMilliseconds: Int32) -> Bool {
        // Authenticate the connected peer, not an untrusted request field.
        #if canImport(Darwin)
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(descriptor, &uid, &gid) == 0, uid == geteuid() else { return false }
        #elseif os(Linux)
        // Linux's SO_PEERCRED ABI uses struct ucred { pid_t; uid_t; gid_t; }.
        // All three fields are native-endian 32-bit values. Use contiguous
        // words, not a Swift struct whose C layout is not guaranteed.
        guard MemoryLayout<pid_t>.size == 4, MemoryLayout<uid_t>.size == 4,
              MemoryLayout<gid_t>.size == 4 else { return false }
        var credentials = [UInt32](repeating: 0, count: 3)
        let expectedLength = socklen_t(3 * MemoryLayout<UInt32>.stride)
        var credentialsLength = expectedLength
        let result = credentials.withUnsafeMutableBytes {
            getsockopt(descriptor, SOL_SOCKET, SO_PEERCRED, $0.baseAddress, &credentialsLength)
        }
        guard result == 0, credentialsLength == expectedLength,
              credentials[1] == UInt32(geteuid()) else { return false }
        #else
        return false
        #endif
        var timeout = timeval()
        timeout.tv_sec = numericCast(timeoutMilliseconds / 1000)
        timeout.tv_usec = numericCast((timeoutMilliseconds % 1000) * 1000)
        let length = socklen_t(MemoryLayout<timeval>.size)
        return setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, length) == 0
            && setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, length) == 0
    }

    static func deadline(after milliseconds: Int32) -> UInt64 {
        DispatchTime.now().uptimeNanoseconds + UInt64(milliseconds) * 1_000_000
    }

    static func waitForReadiness(
        _ descriptor: Int32, events: Int16, deadline: UInt64
    ) throws {
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { throw CompileDaemonError.connectionTimedOut }
            let remaining = deadline - now
            let milliseconds = Int32(min(UInt64(Int32.max), (remaining + 999_999) / 1_000_000))
            var watched = pollfd(fd: descriptor, events: events, revents: 0)
            let ready = poll(&watched, 1, milliseconds)
            if ready > 0 {
                guard DispatchTime.now().uptimeNanoseconds < deadline else {
                    throw CompileDaemonError.connectionTimedOut
                }
                return
            }
            if ready == 0 { throw CompileDaemonError.connectionTimedOut }
            let errorCode = errno
            if errorCode != EINTR { throw socketError("poll", path: "daemon connection", errorCode: errorCode) }
        }
    }

    static func writeAll(_ descriptor: Int32, data: Data, deadline: UInt64? = nil) throws {
        var offset = 0
        while offset < data.count {
            if let deadline {
                try waitForReadiness(descriptor, events: Int16(POLLOUT), deadline: deadline)
            }
            let (count, errorCode) = data.withUnsafeBytes { buffer -> (Int, Int32) in
                guard let baseAddress = buffer.baseAddress else { return (0, EINVAL) }
                let count = DarwinOrGlibc.send(
                    descriptor,
                    baseAddress.advanced(by: offset),
                    buffer.count - offset,
                    nonblocking: deadline != nil
                )
                return (count, errno)
            }
            if count < 0 && errorCode == EINTR { continue }
            if deadline != nil && count < 0 && (errorCode == EAGAIN || errorCode == EWOULDBLOCK) { continue }
            guard count > 0 else { throw socketError("write", path: "daemon connection", errorCode: errorCode) }
            offset += count
        }
    }

    private static func withAddress<Result>(
        path: String,
        _ operation: (UnsafePointer<sockaddr>, socklen_t) -> Result
    ) throws -> Result {
        let bytes = Array(path.utf8CString)
        var address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count <= capacity else {
            throw CompileDaemonError.message("Daemon socket path is too long: \(path)")
        }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutablePointer(to: &address.sun_path) { pathPointer in
            pathPointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
                bytes.withUnsafeBufferPointer { source in
                    destination.update(from: source.baseAddress!, count: bytes.count)
                }
            }
        }
        let addressLength = MemoryLayout<sockaddr_un>.size - capacity + bytes.count
        #if canImport(Darwin)
        address.sun_len = UInt8(addressLength)
        #endif
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                operation($0, socklen_t(addressLength))
            }
        }
    }

    private static func socketError(
        _ operation: String,
        path: String,
        errorCode: Int32 = errno
    ) -> CompileDaemonError {
        CompileDaemonError.message("Daemon socket \(operation) failed at '\(path)': \(String(cString: strerror(errorCode)))")
    }
}

private enum DarwinOrGlibc {
    static func bind(_ descriptor: Int32, _ address: UnsafePointer<sockaddr>, _ length: socklen_t) -> Int32 {
        #if canImport(Darwin)
        Darwin.bind(descriptor, address, length)
        #else
        Glibc.bind(descriptor, address, length)
        #endif
    }

    static func connect(_ descriptor: Int32, _ address: UnsafePointer<sockaddr>, _ length: socklen_t) -> Int32 {
        #if canImport(Darwin)
        Darwin.connect(descriptor, address, length)
        #else
        Glibc.connect(descriptor, address, length)
        #endif
    }

    static func send(_ descriptor: Int32, _ buffer: UnsafeRawPointer, _ count: Int, nonblocking: Bool) -> Int {
        #if os(Linux)
        Glibc.send(descriptor, buffer, count, Int32(MSG_NOSIGNAL) | (nonblocking ? Int32(MSG_DONTWAIT) : 0))
        #else
        Darwin.send(descriptor, buffer, count, nonblocking ? MSG_DONTWAIT : 0)
        #endif
    }

    static func preventBrokenPipeSignal(_ descriptor: Int32) {
        #if canImport(Darwin)
        var enabled: Int32 = 1
        _ = setsockopt(
            descriptor,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &enabled,
            socklen_t(MemoryLayout<Int32>.size)
        )
        #endif
    }
}

private enum CompileDaemonError: Error, LocalizedError {
    case message(String)
    case connectionTimedOut

    var errorDescription: String? {
        switch self {
        case let .message(value): value
        case .connectionTimedOut: "Daemon connection timed out."
        }
    }
}

// Keep the verified parent descriptor alive across bind and cleanup. The final
// component is never followed during metadata lookup or mode changes.
private struct CompileDaemonSocketDirectory {
    let descriptor: Int32
    let path: String
    let name: String
    let identity: stat

    static func sameInode(_ lhs: stat, _ rhs: stat) -> Bool {
        lhs.st_dev == rhs.st_dev && lhs.st_ino == rhs.st_ino
    }

    static func isOwnedSocket(_ info: stat) -> Bool {
        info.st_mode & mode_t(S_IFMT) == mode_t(S_IFSOCK) && info.st_uid == geteuid()
    }

    func matchesPrivatePath() -> Bool {
        var current = stat()
        return lstat(path, &current) == 0
            && Self.sameInode(identity, current)
            && current.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR)
            && current.st_uid == geteuid()
            && current.st_mode & 0o7777 == 0o700
    }

    func socketInfo() -> (stat?, Int32) {
        var info = stat()
        let result = name.withCString {
            let result = fstatat(descriptor, $0, &info, AT_SYMLINK_NOFOLLOW)
            return (result, errno)
        }
        return result.0 == 0 ? (info, 0) : (nil, result.1)
    }

    func unlinkIfSame(_ expected: stat) -> Bool {
        let (current, errorCode) = socketInfo()
        guard let current else { return errorCode == ENOENT }
        guard Self.sameInode(expected, current), Self.isOwnedSocket(current) else { return false }
        let (result, error) = name.withCString {
            let result = unlinkat(descriptor, $0, 0)
            return (result, errno)
        }
        return result == 0 || error == ENOENT
    }
}

final class CompileDaemonServer: @unchecked Sendable {
    private let socketPath: String
    private let clientTimeoutMilliseconds: Int32
    private let environmentDigest: String
    private let handler: (CompileDaemonRequest) -> CompileDaemonResponse?
    private let lock = NSLock()
    private var listener = Int32(-1)
    private var socketDirectory: CompileDaemonSocketDirectory?
    private var socketIdentity: stat?

    init(
        socketPath: String? = nil,
        clientTimeoutMilliseconds: Int32 = 10_000,
        environmentDigest: String? = nil,
        handler: ((CompileDaemonRequest) -> CompileDaemonResponse?)? = nil
    ) {
        self.environmentDigest = environmentDigest
            ?? IncrementalEnvironmentFingerprint.daemonDigest(environment: ProcessInfo.processInfo.environment)
        self.socketPath = socketPath ?? CompileDaemonSocket.defaultPath
        self.clientTimeoutMilliseconds = max(1, clientTimeoutMilliseconds)
        if handler == nil {
            KklibSemaSession.isEnabled = true
        }
        self.handler = handler ?? { CompileDaemonServer.compile($0) }
    }

    func runForeground() -> Int32 {
        do {
            try start()
        } catch {
            FileHandle.standardError.write(Data("kswiftc daemon: \(error)\n".utf8))
            return 1
        }
        print("kswiftc daemon listening at \(socketPath)")
        serveUntilStopped()
        stop()
        return 0
    }

    func start() throws {
        lock.lock()
        defer { lock.unlock() }
        guard listener < 0 else { return }

        let directory = try prepareSocketDirectory()
        var keepDirectory = false
        defer { if !keepDirectory { close(directory.descriptor) } }
        try removeStaleSocket(in: directory)

        let descriptor = CompileDaemonSocket.create()
        guard descriptor >= 0 else {
            throw CompileDaemonError.message("Could not create daemon socket: \(String(cString: strerror(errno)))")
        }
        var createdSocket: stat?
        do {
            guard directory.matchesPrivatePath() else {
                throw CompileDaemonError.message("Daemon socket directory changed before bind.")
            }
            try CompileDaemonSocket.bind(descriptor, path: socketPath)
            let (created, _) = directory.socketInfo()
            guard let created, CompileDaemonSocketDirectory.isOwnedSocket(created) else {
                throw CompileDaemonError.message("Could not verify created daemon socket.")
            }
            createdSocket = created
            // A new pathname socket honors the current umask until chmod.
            // Its owned 0700 parent prevents other users traversing it, and it
            // must not listen until its own permissions and inode are verified.
            // Do not change the process-global umask in an embedded server.
            guard directory.matchesPrivatePath(),
                  directory.name.withCString({
                      fchmodat(directory.descriptor, $0, mode_t(0o600), AT_SYMLINK_NOFOLLOW)
                  }) == 0,
                  let secured = directory.socketInfo().0,
                  CompileDaemonSocketDirectory.sameInode(created, secured),
                  CompileDaemonSocketDirectory.isOwnedSocket(secured),
                  secured.st_mode & 0o7777 == 0o600,
                  directory.matchesPrivatePath() else {
                throw CompileDaemonError.message("Could not secure daemon socket '\(socketPath)'.")
            }
            guard listen(descriptor, 16) == 0 else {
                throw CompileDaemonError.message("Could not listen on daemon socket '\(socketPath)'.")
            }
            socketDirectory = directory
            socketIdentity = created
            keepDirectory = true
            listener = descriptor
        } catch {
            close(descriptor)
            if let createdSocket { _ = directory.unlinkIfSame(createdSocket) }
            throw error
        }
    }

    func serveUntilStopped() {
        lock.lock()
        let descriptor = listener
        lock.unlock()
        guard descriptor >= 0 else { return }

        while true {
            let client = accept(descriptor, nil, nil)
            if client < 0 {
                lock.lock()
                let isStopped = listener < 0
                lock.unlock()
                if isStopped || errno == EINTR { if isStopped { return }; continue }
                return
            }
            guard CompileDaemonSocket.configureAcceptedClient(client, timeoutMilliseconds: clientTimeoutMilliseconds) else {
                close(client)
                continue
            }
            DarwinOrGlibc.preventBrokenPipeSignal(client)
            serve(client)
        }
    }

    func stop() {
        lock.lock()
        let descriptor = listener
        listener = -1
        let directory = socketDirectory
        let identity = socketIdentity
        socketDirectory = nil
        socketIdentity = nil

        if descriptor >= 0 {
            _ = shutdown(descriptor, Int32(SHUT_RDWR))
            close(descriptor)
        }
        if let directory {
            if let identity { _ = directory.unlinkIfSame(identity) }
            close(directory.descriptor)
        }
        lock.unlock()
    }

    private func prepareSocketDirectory() throws -> CompileDaemonSocketDirectory {
        guard !socketPath.utf8.contains(0) else {
            throw CompileDaemonError.message("Invalid daemon socket path.")
        }
        let url = URL(fileURLWithPath: socketPath)
        let path = url.deletingLastPathComponent().path
        let name = url.lastPathComponent
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
            throw CompileDaemonError.message("Invalid daemon socket filename.")
        }
        try FileManager.default.createDirectory(
            atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let descriptor = path.withCString { open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) }
        guard descriptor >= 0 else {
            throw CompileDaemonError.message("Could not open daemon socket directory without following a symlink: \(path)")
        }
        var keep = false
        defer { if !keep { close(descriptor) } }
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == geteuid(),
              fchmod(descriptor, mode_t(0o700)) == 0 else {
            throw CompileDaemonError.message("Daemon socket directory is not a private directory owned by the current user: \(path)")
        }
        let directory = CompileDaemonSocketDirectory(descriptor: descriptor, path: path, name: name, identity: info)
        guard directory.matchesPrivatePath() else {
            throw CompileDaemonError.message("Daemon socket directory changed while it was secured.")
        }
        keep = true
        return directory
    }

    private func removeStaleSocket(in directory: CompileDaemonSocketDirectory) throws {
        guard directory.matchesPrivatePath() else {
            throw CompileDaemonError.message("Daemon socket directory changed before stale-socket inspection.")
        }
        let (info, errorCode) = directory.socketInfo()
        guard let info else {
            if errorCode == ENOENT { return }
            throw CompileDaemonError.message("Could not inspect daemon socket '\(socketPath)'.")
        }
        guard CompileDaemonSocketDirectory.isOwnedSocket(info) else {
            throw CompileDaemonError.message("Refusing to replace a non-owned daemon socket path: \(socketPath)")
        }

        let probe = CompileDaemonSocket.create()
        guard probe >= 0 else { throw CompileDaemonError.message("Could not probe existing daemon socket.") }
        let isListening: Bool
        do {
            isListening = try CompileDaemonSocket.isListening(probe, path: socketPath)
        } catch {
            close(probe)
            throw error
        }
        close(probe)
        if isListening {
            throw CompileDaemonError.message("A kswiftc daemon is already listening at \(socketPath)")
        }
        guard directory.matchesPrivatePath(), directory.unlinkIfSame(info) else {
            throw CompileDaemonError.message("Could not remove unchanged stale daemon socket '\(socketPath)'.")
        }
    }

    private func serve(_ descriptor: Int32) {
        defer { close(descriptor) }
        do {
            guard let requestData = try readRequest(from: descriptor),
                  let request = try? JSONDecoder().decode(CompileDaemonRequest.self, from: requestData),
                  request.environmentDigest == environmentDigest
            else {
                try writeResponse(nil, to: descriptor)
                return
            }
            guard let response = handler(request) else { return }
            try writeResponse(response, to: descriptor)
        } catch CompileDaemonError.connectionTimedOut {
            // This peer exceeded its I/O budget; do not start another write.
            // The accept loop resumes after the descriptor is closed.
            return
        } catch {
            let response = CompileDaemonResponse(exitCode: 1, stdout: "", stderr: "kswiftc daemon: \(error)\n")
            try? writeResponse(response, to: descriptor)
        }
    }

    private func writeResponse(_ response: CompileDaemonResponse?, to descriptor: Int32) throws {
        // Compilation itself is not subject to the socket I/O deadline.
        try CompileDaemonSocket.writeAll(
            descriptor, data: Self.encode(response),
            deadline: CompileDaemonSocket.deadline(after: clientTimeoutMilliseconds)
        )
    }

    private func readRequest(from descriptor: Int32) throws -> Data? {
        let maximumRequestSize = 4 * 1024 * 1024
        let deadline = CompileDaemonSocket.deadline(after: clientTimeoutMilliseconds)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count <= maximumRequestSize {
            try CompileDaemonSocket.waitForReadiness(descriptor, events: Int16(POLLIN), deadline: deadline)
            let requested = min(buffer.count, maximumRequestSize + 1 - data.count)
            let (count, errorCode) = buffer.withUnsafeMutableBytes { bytes -> (Int, Int32) in
                let count = recv(descriptor, bytes.baseAddress, requested, Int32(MSG_DONTWAIT))
                return (count, errno)
            }
            if count < 0 && (errorCode == EINTR || errorCode == EAGAIN || errorCode == EWOULDBLOCK) { continue }
            if count == 0 { break }
            guard count > 0 else {
                throw CompileDaemonError.message("Daemon connection read failed: \(String(cString: strerror(errorCode)))")
            }
            let chunk = buffer.prefix(count)
            if let newline = chunk.firstIndex(of: 10) {
                let length = data.count + newline
                guard length <= maximumRequestSize else { return nil }
                data.append(contentsOf: chunk[..<newline])
                return data
            }
            data.append(contentsOf: chunk)
        }
        return nil
    }

    private static func encode(_ response: CompileDaemonResponse?) -> Data {
        var data = (try? JSONEncoder().encode(CompileDaemonReply(result: response))) ?? Data("{}".utf8)
        data.append(10)
        return data
    }

    private static func compile(_ request: CompileDaemonRequest) -> CompileDaemonResponse {
        let previousDirectory = FileManager.default.currentDirectoryPath
        guard FileManager.default.changeCurrentDirectoryPath(request.workingDirectory) else {
            return CompileDaemonResponse(
                exitCode: 1,
                stdout: "",
                stderr: "Cannot enter working directory: \(request.workingDirectory)\n"
            )
        }
        defer { _ = FileManager.default.changeCurrentDirectoryPath(previousDirectory) }
        return CLIOutputCapture.run {
            CLICompilerService.shared.run(args: request.arguments, invocation: .daemon)
        }
    }
}

enum CompileDaemonClient {
    static func request(
        arguments: [String],
        socketPath: String? = nil,
        workingDirectory: String = FileManager.default.currentDirectoryPath,
        environmentDigest: String? = nil
    ) -> CompileDaemonResponse? {
        let resolvedSocketPath = socketPath ?? CompileDaemonSocket.defaultPath
        let descriptor = CompileDaemonSocket.create()
        guard descriptor >= 0 else { return nil }
        do {
            try CompileDaemonSocket.connect(descriptor, path: resolvedSocketPath)
        } catch {
            close(descriptor)
            return nil
        }

        let connection = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { connection.closeFile() }
        let request = CompileDaemonRequest(
            arguments: arguments,
            workingDirectory: workingDirectory,
            environmentDigest: environmentDigest ?? IncrementalEnvironmentFingerprint.daemonDigest(
                environment: ProcessInfo.processInfo.environment
            )
        )
        do {
            var requestData = try JSONEncoder().encode(request)
            requestData.append(10)
            try CompileDaemonSocket.writeAll(descriptor, data: requestData)
            _ = shutdown(descriptor, Int32(SHUT_WR))
            guard let responseData = try connection.readToEnd(),
                  let newline = responseData.firstIndex(of: 10)
            else { return nil }
            return try JSONDecoder().decode(CompileDaemonReply.self, from: Data(responseData[..<newline])).result
        } catch {
            return nil
        }
    }
}

enum CLIOutputCapture {
    static func run(_ body: () -> Int32) -> CompileDaemonResponse {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftc-daemon-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return CompileDaemonResponse(exitCode: 1, stdout: "", stderr: "Cannot create output capture directory: \(error)\n")
        }
        defer { try? FileManager.default.removeItem(at: directory) }

        let stdoutPath = directory.appendingPathComponent("stdout").path
        let stderrPath = directory.appendingPathComponent("stderr").path
        let stdoutFD = open(stdoutPath, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        let stderrFD = open(stderrPath, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        guard stdoutFD >= 0, stderrFD >= 0 else {
            if stdoutFD >= 0 { close(stdoutFD) }
            if stderrFD >= 0 { close(stderrFD) }
            return CompileDaemonResponse(exitCode: 1, stdout: "", stderr: "Cannot open output capture files.\n")
        }
        defer {
            close(stdoutFD)
            close(stderrFD)
        }
        guard let exitCode = withRedirectedCompilerOutput(outFD: stdoutFD, errFD: stderrFD, body) else {
            return CompileDaemonResponse(exitCode: 1, stdout: "", stderr: "Cannot redirect compiler output.\n")
        }

        let stdout = (try? String(contentsOfFile: stdoutPath, encoding: .utf8)) ?? ""
        let stderr = (try? String(contentsOfFile: stderrPath, encoding: .utf8)) ?? ""
        return CompileDaemonResponse(exitCode: exitCode, stdout: stdout, stderr: stderr)
    }
}
