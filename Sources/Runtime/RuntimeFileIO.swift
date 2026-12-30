import Foundation
import RuntimeABI
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif


final class RuntimeFileBox {
    let path: String
    init(_ path: String) { self.path = path }
}

final class RuntimeClassLoaderBox {}

private func runtimeFileBox(from raw: Int) -> RuntimeFileBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeFileBox.self)
}

private func resourceRootDirectory() -> URL {
    if let env = ProcessInfo.processInfo.environment["KSWIFTK_RESOURCE_ROOT"], !env.isEmpty {
        return URL(fileURLWithPath: env, isDirectory: true)
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
}

private func resourcePath(named name: String) -> (root: URL, candidate: URL, components: [String])? {
    guard !name.isEmpty else { return nil }
    let root = resourceRootDirectory().standardizedFileURL
    let resolved = root.appendingPathComponent(name).standardizedFileURL
    let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
    guard resolved.path == root.path || resolved.path.hasPrefix(rootPath) else {
        return nil
    }
    let relativePath = String(resolved.path.dropFirst(rootPath.count))
    let components = relativePath.split(separator: "/").map(String.init)
    return (root, resolved, components)
}

private func openResourceComponents(rootDescriptor: Int32, components: [String]) -> Int32? {
    var directoryDescriptor = rootDescriptor
    for (index, component) in components.enumerated() {
        let isLast = index == components.count - 1
        let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | (isLast ? 0 : O_DIRECTORY)
        let nextDescriptor = component.withCString {
            openat(directoryDescriptor, $0, flags)
        }
        close(directoryDescriptor)
        guard nextDescriptor >= 0 else { return nil }
        directoryDescriptor = nextDescriptor
    }
    return directoryDescriptor
}

private func openResourceFileDescriptor(named name: String) -> (url: URL, descriptor: Int32)? {
    guard let path = resourcePath(named: name) else { return nil }
    let rootDescriptor = path.root.path.withCString {
        open($0, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    }
    guard rootDescriptor >= 0 else { return nil }

    guard !path.components.isEmpty else {
        return (path.candidate, rootDescriptor)
    }

    #if canImport(Darwin)
    let relativePath = path.components.joined(separator: "/")
    let descriptor = relativePath.withCString {
        openat(rootDescriptor, $0, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_RESOLVE_BENEATH)
    }
    let openError = errno
    guard descriptor >= 0 else {
        if openError == EINVAL {
            // Older Darwin kernels may not recognize the resolution flags.
            guard let fallbackDescriptor = openResourceComponents(
                rootDescriptor: rootDescriptor,
                components: path.components
            ) else { return nil }
            return (path.candidate, fallbackDescriptor)
        }
        close(rootDescriptor)
        return nil
    }
    close(rootDescriptor)
    return (path.candidate, descriptor)
    #else
    guard let descriptor = openResourceComponents(
        rootDescriptor: rootDescriptor,
        components: path.components
    ) else { return nil }
    return (path.candidate, descriptor)
    #endif
}

private func readResourceData(from descriptor: Int32) -> Data? {
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 16 * 1024)
    while true {
        let count = read(descriptor, &buffer, buffer.count)
        if count == 0 { return data }
        guard count > 0 else { return nil }
        data.append(contentsOf: buffer.prefix(count))
    }
}

private func existingResourceURL(named name: String) -> URL? {
    guard let opened = openResourceFileDescriptor(named: name) else { return nil }
    close(opened.descriptor)
    return opened.url
}

private func runtimeOptionalFileIOStringArgument(_ raw: Int) -> String? {
    guard raw != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: raw)
    else {
        return nil
    }
    return extractString(from: ptr).map(KotlinStringSurrogateEncoding.unicodeString)
}

private func runtimeOptionalFileBoxArgument(_ raw: Int) -> RuntimeFileBox? {
    guard raw != runtimeNullSentinelInt else {
        return nil
    }
    return runtimeFileBox(from: raw)
}

private func runtimeDeprecatedTempRootDirectory(directoryRaw: Int) -> String {
    if let directory = runtimeOptionalFileBoxArgument(directoryRaw) {
        return directory.path
    }
    return NSTemporaryDirectory()
}

private func runtimeDeprecatedTempPrefix(_ raw: Int) -> String {
    runtimeOptionalFileIOStringArgument(raw) ?? "tmp"
}

private func runtimeDeprecatedTempSuffix(_ raw: Int, default defaultValue: String) -> String {
    runtimeOptionalFileIOStringArgument(raw) ?? defaultValue
}

// Each user-supplied fragment must be a single path component. A literal
// dot within a name is fine; a parent-directory segment is not.
private func runtimeValidateTempNameFragment(_ fragment: String) throws {
    guard fragment != "..", !fragment.utf8.contains(where: { $0 == 0 || $0 == 47 || $0 == 92 }) else {
        throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(
            message: "Temporary name prefix and suffix must be path components."
        ))
    }
}

// Internal UUID injection allows deterministic collision tests without exposing a
// new ABI or requiring a race against a random production filename.
func runtimeCreateExclusiveTempPath(
    rootDirectory: String,
    prefix: String,
    suffix: String,
    isDirectory: Bool,
    makeUUID: () -> UUID = { UUID() }
) throws -> String {
    try runtimeValidateTempNameFragment(prefix)
    try runtimeValidateTempNameFragment(suffix)
    guard !rootDirectory.utf8.contains(0) else {
        throw RuntimeThrownHandle(runtimeAllocateFileSystemException(
            file: rootDirectory, reason: "Invalid temporary root directory."
        ))
    }

    var fullPath = rootDirectory
    for _ in 0..<10 {
        let name = "\(prefix)\(makeUUID().uuidString)\(suffix)"
        fullPath = (rootDirectory as NSString).appendingPathComponent(name)
        let creationError: Int32
        if isDirectory {
            let (result, error) = fullPath.withCString {
                let result = mkdir($0, mode_t(0o700))
                return (result, errno)
            }
            if result == 0 { return fullPath }
            creationError = error
        } else {
            let (descriptor, error) = fullPath.withCString {
                let descriptor = open($0, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
                return (descriptor, errno)
            }
            if descriptor >= 0 {
                close(descriptor)
                return fullPath
            }
            creationError = error
        }
        // Exclusive creation never opens/truncates a collision, including a
        // symlink. Retry only a collision; all other failures remain throws.
        if creationError != EEXIST { break }
    }
    throw RuntimeThrownHandle(runtimeAllocateFileSystemException(
        file: fullPath,
        reason: isDirectory ? "Failed to create the temporary directory." : "Failed to create the temporary file."
    ))
}

private func runtimeCreateDeprecatedTempFile(
    prefixRaw: Int,
    suffixRaw: Int,
    directoryRaw: Int
) throws -> Int {
    let fullPath = try runtimeCreateExclusiveTempPath(
        rootDirectory: runtimeDeprecatedTempRootDirectory(directoryRaw: directoryRaw),
        prefix: runtimeDeprecatedTempPrefix(prefixRaw),
        suffix: runtimeDeprecatedTempSuffix(suffixRaw, default: ".tmp"),
        isDirectory: false
    )
    return registerRuntimeObject(RuntimeFileBox(fullPath))
}

private func runtimeCreateDeprecatedTempDirectory(
    prefixRaw: Int,
    suffixRaw: Int,
    directoryRaw: Int
) throws -> Int {
    let fullPath = try runtimeCreateExclusiveTempPath(
        rootDirectory: runtimeDeprecatedTempRootDirectory(directoryRaw: directoryRaw),
        prefix: runtimeDeprecatedTempPrefix(prefixRaw),
        suffix: runtimeDeprecatedTempSuffix(suffixRaw, default: ".tmp"),
        isDirectory: true
    )
    return registerRuntimeObject(RuntimeFileBox(fullPath))
}

@_cdecl("__kk_io_createTempDir_default")
public func __kk_io_createTempDir_default(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempDirectory(
            prefixRaw: runtimeNullSentinelInt,
            suffixRaw: runtimeNullSentinelInt,
            directoryRaw: runtimeNullSentinelInt
        )
    }
}

@_cdecl("__kk_io_createTempDir_prefix")
public func __kk_io_createTempDir_prefix(_ prefixRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempDirectory(
            prefixRaw: prefixRaw,
            suffixRaw: runtimeNullSentinelInt,
            directoryRaw: runtimeNullSentinelInt
        )
    }
}

@_cdecl("__kk_io_createTempDir_prefix_suffix")
public func __kk_io_createTempDir_prefix_suffix(_ prefixRaw: Int, _ suffixRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempDirectory(
            prefixRaw: prefixRaw,
            suffixRaw: suffixRaw,
            directoryRaw: runtimeNullSentinelInt
        )
    }
}

@_cdecl("__kk_io_createTempDir")
public func __kk_io_createTempDir(_ prefixRaw: Int, _ suffixRaw: Int, _ directoryRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempDirectory(
            prefixRaw: prefixRaw,
            suffixRaw: suffixRaw,
            directoryRaw: directoryRaw
        )
    }
}

@_cdecl("__kk_io_createTempFile_default")
public func __kk_io_createTempFile_default(_ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempFile(
            prefixRaw: runtimeNullSentinelInt,
            suffixRaw: runtimeNullSentinelInt,
            directoryRaw: runtimeNullSentinelInt
        )
    }
}

@_cdecl("__kk_io_createTempFile_prefix")
public func __kk_io_createTempFile_prefix(_ prefixRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempFile(
            prefixRaw: prefixRaw,
            suffixRaw: runtimeNullSentinelInt,
            directoryRaw: runtimeNullSentinelInt
        )
    }
}

@_cdecl("__kk_io_createTempFile_prefix_suffix")
public func __kk_io_createTempFile_prefix_suffix(_ prefixRaw: Int, _ suffixRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempFile(
            prefixRaw: prefixRaw,
            suffixRaw: suffixRaw,
            directoryRaw: runtimeNullSentinelInt
        )
    }
}

@_cdecl("__kk_io_createTempFile")
public func __kk_io_createTempFile(_ prefixRaw: Int, _ suffixRaw: Int, _ directoryRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        try runtimeCreateDeprecatedTempFile(
            prefixRaw: prefixRaw,
            suffixRaw: suffixRaw,
            directoryRaw: directoryRaw
        )
    }
}


// java.io.File on Unix normalizes repeated separators and trailing slashes,
// but leaves dot segments, backslashes and all non-separator bytes untouched.
// These are lexical operations only; do not resolve or inspect the file system.
private func runtimeNormalizeJavaFilePath(_ path: String) -> String {
    let bytes = path.utf8
    var previousWasSeparator = false
    var needsNormalization = false
    for byte in bytes {
        if byte == 0x2F && previousWasSeparator {
            needsNormalization = true
            break
        }
        previousWasSeparator = byte == 0x2F
    }
    guard needsNormalization || (bytes.count > 1 && bytes.last == 0x2F) else {
        return path
    }
    var normalized: [UInt8] = []
    normalized.reserveCapacity(bytes.count)
    for byte in bytes {
        if byte == 0x2F && normalized.last == 0x2F { continue }
        normalized.append(byte)
    }
    if normalized.count > 1 && normalized.last == 0x2F {
        normalized.removeLast()
    }
    return String(decoding: normalized, as: UTF8.self)
}

private func runtimeResolveJavaFilePath(parent: String, child: String) -> String {
    let normalizedParent = runtimeNormalizeJavaFilePath(parent)
    let parent = normalizedParent.isEmpty ? "/" : normalizedParent
    let child = runtimeNormalizeJavaFilePath(child)
    if child.isEmpty || child == "/" { return parent }
    if parent == "/" {
        return child.utf8.first == 0x2F ? child : parent + child
    }
    return child.utf8.first == 0x2F ? parent + child : parent + "/" + child
}

@_cdecl("__kk_file_new")
public func __kk_file_new(_ pathRaw: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: pathRaw),
          let path = extractString(from: ptr).map(KotlinStringSurrogateEncoding.unicodeString)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_file_new received invalid path")
    }
    return registerRuntimeObject(RuntimeFileBox(runtimeNormalizeJavaFilePath(path)))
}

@_cdecl("__kk_file_new_parent_child")
public func __kk_file_new_parent_child(_ parentRaw: Int, _ childRaw: Int) -> Int {
    guard let parentPtr = UnsafeMutableRawPointer(bitPattern: parentRaw),
          let parent = extractString(from: parentPtr).map(KotlinStringSurrogateEncoding.unicodeString)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_file_new_parent_child received invalid parent")
    }
    guard let childPtr = UnsafeMutableRawPointer(bitPattern: childRaw),
          let child = extractString(from: childPtr).map(KotlinStringSurrogateEncoding.unicodeString)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_file_new_parent_child received invalid child")
    }
    let path = runtimeResolveJavaFilePath(parent: parent, child: child)
    return registerRuntimeObject(RuntimeFileBox(path))
}

@_cdecl("__kk_file_readText")
public func __kk_file_readText(
    _ fileRaw: Int,
    _ charsetTag: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeMakeUTF8StringRaw("")) {
        guard let file = runtimeFileBox(from: fileRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_file_readText received invalid File handle")
        }
        do {
            if charsetTag == CharsetTag.utf8.rawValue {
                let bytes = try Data(contentsOf: URL(fileURLWithPath: file.path))
                let content = runtimeValidatedUTF8String(bytes) ?? runtimeDecodeJavaCharsetUTF8(Array(bytes))
                return runtimeMakeUTF8StringRaw(content)
            }
            let content = try String(contentsOfFile: file.path, encoding: outputStreamEncoding(for: charsetTag))
            return runtimeMakeUTF8StringRaw(content)
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateFileSystemException(
                file: file.path,
                reason: error.localizedDescription
            ))
        }
    }
}

@_cdecl("__kk_classloader_getSystemClassLoader")
public func __kk_classloader_getSystemClassLoader() -> Int {
    registerRuntimeObject(RuntimeClassLoaderBox())
}

@_cdecl("__kk_classloader_getResource")
public func __kk_classloader_getResource(_ loaderRaw: Int, _ nameRaw: Int) -> Int {
    guard UnsafeMutableRawPointer(bitPattern: loaderRaw).flatMap({ tryCast($0, to: RuntimeClassLoaderBox.self) }) != nil else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_classloader_getResource received invalid ClassLoader handle")
    }
    guard let ptr = UnsafeMutableRawPointer(bitPattern: nameRaw),
          let name = extractString(from: ptr).map(KotlinStringSurrogateEncoding.unicodeString),
          let url = existingResourceURL(named: name)
    else {
        return runtimeNullSentinelInt
    }
    return runtimeMakeUTF8StringRaw(url.path)
}

@_cdecl("__kk_classloader_getResourceAsStream")
public func __kk_classloader_getResourceAsStream(_ loaderRaw: Int, _ nameRaw: Int) -> Int {
    guard UnsafeMutableRawPointer(bitPattern: loaderRaw).flatMap({ tryCast($0, to: RuntimeClassLoaderBox.self) }) != nil else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_classloader_getResourceAsStream received invalid ClassLoader handle")
    }
    guard let ptr = UnsafeMutableRawPointer(bitPattern: nameRaw),
          let name = extractString(from: ptr).map(KotlinStringSurrogateEncoding.unicodeString),
          let opened = openResourceFileDescriptor(named: name)
    else {
        return runtimeNullSentinelInt
    }
    defer { close(opened.descriptor) }
    guard let data = readResourceData(from: opened.descriptor) else {
        return runtimeNullSentinelInt
    }
    return runtimeRegisterIoStream(
        RuntimeInputStreamBox(data: data),
        fqName: "java.io.InputStream",
        input: true
    )
}

@_cdecl("__kk_resource_exists")
public func __kk_resource_exists(_ nameRaw: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: nameRaw),
          let name = extractString(from: ptr).map(KotlinStringSurrogateEncoding.unicodeString)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_resource_exists received invalid name")
    }
    return kk_box_bool(existingResourceURL(named: name) != nil ? 1 : 0)
}

@_cdecl("__kk_readResourceAsText")
public func __kk_readResourceAsText(_ nameRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeMakeUTF8StringRaw("")) {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: nameRaw),
              let name = extractString(from: ptr).map(KotlinStringSurrogateEncoding.unicodeString)
        else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_readResourceAsText received invalid name")
        }
        guard let opened = openResourceFileDescriptor(named: name) else {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: "Resource not found: \(name)"))
        }
        defer { close(opened.descriptor) }
        do {
            guard let data = readResourceData(from: opened.descriptor),
                  let text = String(data: data, encoding: .utf8)
            else {
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
            return runtimeMakeUTF8StringRaw(text)
        } catch let failure as RuntimeThrownHandle {
            throw failure
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
        }
    }
}


@_cdecl("__kk_file_path")
public func __kk_file_path(_ fileRaw: Int) -> Int {
    guard let file = runtimeFileBox(from: fileRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_file_path received invalid File handle")
    }
    return runtimeMakeUTF8StringRaw(file.path)
}


private func runtimeBufferedReaderBox(from raw: Int) -> RuntimeBufferedReaderBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeBufferedReaderBox.self)
}

func runtimeKotlinReaderCharSource(from raw: Int) -> RuntimeKotlinReaderCharSource? {
    guard raw != runtimeNullSentinelInt,
          let typeID = runtimeObjectTypeID(rawValue: raw),
          runtimeIsAssignable(
              sourceTypeID: typeID,
              targetTypeID: runtimeStableNominalTypeID(fqName: "java.io.Reader")
          )
    else { return nil }
    return RuntimeKotlinReaderCharSource(readerRaw: raw)
}

func runtimeReaderCharSource(from raw: Int) -> (any RuntimeReaderCharSource)? {
    if let reader = runtimeBufferedReaderBox(from: raw) { return reader }
    return runtimeKotlinReaderCharSource(from: raw)
}

private func runtimeInputStreamBox(from raw: Int) -> RuntimeInputStreamBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeInputStreamBox.self)
}

@_cdecl("__kk_input_stream_reader_new")
public func __kk_input_stream_reader_new(_ streamRaw: Int) -> Int {
    let stream = runtimeInputStreamBox(from: streamRaw).map { $0 as any RuntimeReaderInputStream }
        ?? runtimeSequenceInputStreamBox(from: streamRaw).map { $0 as any RuntimeReaderInputStream }
        ?? runtimeKotlinInputStream(from: streamRaw).map { $0 as any RuntimeReaderInputStream }
    guard let stream else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_reader_new received invalid InputStream handle")
    }
    let readerRaw = registerRuntimeObject(RuntimeBufferedReaderBox(inputStream: stream))
    runtimeRegisterJavaReader(readerRaw, fqName: "java.io.InputStreamReader", parentFQName: "java.io.Reader")
    return readerRaw
}

@_cdecl("__kk_buffered_reader_new")
public func __kk_buffered_reader_new(_ readerRaw: Int) -> Int {
    guard let reader = runtimeReaderCharSource(from: readerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_new received invalid Reader handle")
    }
    let bufferedReaderRaw = registerRuntimeObject(RuntimeBufferedReaderBox(reader: reader))
    runtimeRegisterJavaReader(bufferedReaderRaw, fqName: "java.io.BufferedReader", parentFQName: "java.io.Reader")
    return bufferedReaderRaw
}

private func runtimeByteArrayBytes(from raw: Int) -> [UInt8]? {
    if let array = runtimeArrayBox(from: raw) {
        return array.elements.map { UInt8(truncatingIfNeeded: $0) }
    }
    if let list = runtimeListBox(from: raw) {
        return list.elements.map { UInt8(truncatingIfNeeded: kk_unbox_int($0)) }
    }
    return nil
}

func runtimeOutputStreamBox(from raw: Int) -> RuntimeOutputStreamBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeOutputStreamBox.self)
}

@_cdecl("__kk_buffered_reader_readLine")
public func __kk_buffered_reader_readLine(_ readerRaw: Int) -> Int {
    guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_readLine received invalid BufferedReader handle")
    }
    guard let line = reader.readLine() else {
        return runtimeNullSentinelInt
    }
    return runtimeMakeStringRaw(line)
}

@_cdecl("__kk_buffered_reader_readLines")
public func __kk_buffered_reader_readLines(_ readerRaw: Int) -> Int {
    guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_readLines received invalid BufferedReader handle")
    }
    let lines = reader.readLines()
    return registerRuntimeObject(RuntimeListBox(elements: lines.map { runtimeMakeStringRaw($0) }))
}

@_cdecl("__kk_buffered_reader_close")
public func __kk_buffered_reader_close(_ readerRaw: Int) -> Int {
    guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_close received invalid BufferedReader handle")
    }
    reader.close()
    return 0
}

@_cdecl("__kk_buffered_reader_read")
public func __kk_buffered_reader_read(_ readerRaw: Int) -> Int {
    guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_read received invalid BufferedReader handle")
    }
    return reader.read()
}

@_cdecl("__kk_buffered_reader_ready")
public func __kk_buffered_reader_ready(_ readerRaw: Int) -> Int {
    guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_ready received invalid BufferedReader handle")
    }
    return kk_box_bool(reader.ready() ? 1 : 0)
}

final class RuntimeBufferedLineIteratorBox {
    private let reader: RuntimeBufferedReaderBox
    private var prefetchedLine: String?
    private var finished = false

    init(reader: RuntimeBufferedReaderBox) {
        self.reader = reader
    }

    func hasNext() -> Bool {
        if prefetchedLine == nil, !finished {
            if let line = reader.readLine() {
                prefetchedLine = line
            } else {
                finished = true
            }
        }
        return prefetchedLine != nil
    }

    func next() -> String? {
        guard hasNext() else { return nil }
        defer { prefetchedLine = nil }
        return prefetchedLine
    }
}

func runtimeBufferedLineIteratorBox(from raw: Int) -> RuntimeBufferedLineIteratorBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeBufferedLineIteratorBox.self)
}

func runtimeBufferedLineIteratorHasNext(_ iterRaw: Int) -> Int? {
    guard let iter = runtimeBufferedLineIteratorBox(from: iterRaw) else { return nil }
    return iter.hasNext() ? 1 : 0
}

func runtimeBufferedLineIteratorNext(
    _ iterRaw: Int,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int? {
    guard let iter = runtimeBufferedLineIteratorBox(from: iterRaw) else { return nil }
    guard let line = iter.next() else {
        runtimeSetThrown(
            outThrown,
            runtimeAllocateNoSuchElementException(message: "BufferedReader line iterator has no next element.")
        )
        return 0
    }
    return runtimeMakeStringRaw(line)
}

@_cdecl("__kk_buffered_reader_iterator")
public func __kk_buffered_reader_iterator(_ readerRaw: Int) -> Int {
    guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_iterator received invalid BufferedReader handle")
    }
    return registerRuntimeObject(RuntimeBufferedLineIteratorBox(reader: reader))
}

@_cdecl("__kk_buffered_reader_useLines")
public func __kk_buffered_reader_useLines(_ readerRaw: Int, _ fnPtr: Int, _ closureRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_useLines received invalid BufferedReader handle")
        }
        let linesSequence = RuntimeSequenceBox(
            steps: [
                .pullSource {
                    reader.readLine().map(runtimeMakeStringRaw)
                },
            ],
            constrainOnceState: RuntimeSequenceConstrainOnceState()
        )
        let linesSequenceRaw = registerRuntimeObject(linesSequence)
        var thrown = 0
        let result = runtimeInvokeCollectionLambda1(fnPtr: fnPtr, closureRaw: closureRaw, value: linesSequenceRaw, outThrown: &thrown)
        reader.close()
        if thrown != 0 {
            throw RuntimeThrownHandle(thrown)
        }
        return result
    }
}

// via `outThrown`). Unlike `useLines`, the reader is NOT automatically closed
// after iteration ends — this mirrors the JVM contract where `forEachLine`
// leaves the reader open.
@_cdecl("__kk_buffered_reader_forEachLine")
public func __kk_buffered_reader_forEachLine(
    _ readerRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let reader = runtimeBufferedReaderBox(from: readerRaw) else {
            fatalError(
                "KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_reader_forEachLine received invalid BufferedReader handle"
            )
        }
        while let line = reader.readLine() {
            let lineRaw = runtimeMakeStringRaw(line)
            var thrown = 0
            _ = runtimeInvokeCollectionLambda1(fnPtr: fnPtr, closureRaw: closureRaw, value: lineRaw, outThrown: &thrown)
            if thrown != 0 {
                throw RuntimeThrownHandle(thrown)
            }
        }
        return 0
    }
}

// Reader.readText consumes the remaining text without closing the reader.
@_cdecl("__kk_reader_readText")
public func __kk_reader_readText(_ readerRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let reader = runtimeReaderCharSource(from: readerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_reader_readText received invalid Reader handle")
        }
        return runtimeMakeStringRaw(try reader.readText())
    }
}

@_cdecl("__kk_reader_read_range")
public func __kk_reader_read_range(
    _ readerRaw: Int,
    _ bufferRaw: Int,
    _ offsetRaw: Int,
    _ lengthRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: -1) {
        guard let source = runtimeReaderCharSource(from: readerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_reader_read_range received invalid Reader handle")
        }
        guard let array = runtimeArrayBox(from: bufferRaw) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected CharArray buffer"))
        }
        let offset = offsetRaw
        let length = lengthRaw
        guard offset >= 0, length >= 0, offset <= array.count - length else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "offset=\(offset) length=\(length) size=\(array.count)"
            ))
        }
        // Kotlin-source readers (StringReader, user `Reader` subclasses) dispatch
        // their own 3-arg implementation straight into the caller's buffer —
        // staging through this transient charSource would buffer up to 4096
        // units per refill and silently drop everything past `length` on the
        // next call (KUU-4044).
        if let kotlinSource = source as? RuntimeKotlinReaderCharSource {
            return kotlinSource.readRangeInto(
                bufferRaw: bufferRaw,
                offset: offset,
                length: length,
                outThrown: outThrown
            )
        }
        if length == 0 { return 0 }
        var copied = 0
        while copied < length {
            let value = source.read()
            if value < 0 { break }
            array[offset + copied] = value
            copied += 1
        }
        if copied == 0 {
            if let kotlinSource = source as? RuntimeKotlinReaderCharSource, kotlinSource.thrown != 0 {
                throw RuntimeThrownHandle(kotlinSource.thrown)
            }
            return -1
        }
        return copied
    }
}

/// `java.io.Reader.read(CharArray)` (KUU-4044) — the JVM concrete overload
/// that delegates to `read(cbuf, 0, cbuf.length)`. Forwarding to
/// `__kk_reader_read_range` keeps the virtual char-source contract (box fast
/// path or Kotlin-reader vtable source) as the single implementation, so a
/// subclass's 3-arg override still supplies the chars.
@_cdecl("__kk_reader_read")
public func __kk_reader_read(
    _ readerRaw: Int,
    _ bufferRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: -1) {
        guard let array = runtimeArrayBox(from: bufferRaw) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected CharArray buffer"))
        }
        return __kk_reader_read_range(readerRaw, bufferRaw, 0, array.count, outThrown)
    }
}

// The private boundary takes an Int CharsetTag. Source wrappers extract it
// from the public Charset object before invoking this unchanged ABI.
@_cdecl("__kk_input_stream_bufferedReader")
public func __kk_input_stream_bufferedReader(
    _ streamRaw: Int, _ charsetRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        let bytes = __kk_input_stream_readAllBytes(streamRaw, outThrown)
        if let outThrown, outThrown.pointee != 0 { return 0 }
        let text = __kk_bytearray_decodeToString_charset(bytes, charsetRaw)
        guard let pointer = UnsafeMutableRawPointer(bitPattern: text),
              let decoded = extractString(from: pointer) else { return 0 }
        let utf8 = Data(KotlinStringSurrogateEncoding.unicodeString(decoded).utf8)
        let readerRaw = registerRuntimeObject(RuntimeBufferedReaderBox(data: utf8))
        runtimeRegisterJavaReader(readerRaw, fqName: "java.io.BufferedReader", parentFQName: "java.io.Reader")
        return readerRaw
    }
}


private func runtimeBufferedWriterBox(from raw: Int) -> RuntimeBufferedWriterBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeBufferedWriterBox.self)
}

private func runtimeStringWriterBox(from raw: Int) -> RuntimeStringWriterBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeStringWriterBox.self)
}

private func runtimeStringWriterNew(initialCapacity: Int?) -> Int {
    runtimeRegisterJavaWriter(
        RuntimeStringWriterBox(initialCapacity: initialCapacity),
        fqName: "java.io.StringWriter",
        parentFQName: "java.io.Writer"
    )
}

@_cdecl("__kk_string_writer_new_default")
public func __kk_string_writer_new_default() -> Int {
    runtimeStringWriterNew(initialCapacity: nil)
}

@_cdecl("__kk_string_writer_new")
public func __kk_string_writer_new(_ initialSize: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard initialSize >= 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Negative buffer size"))
        }
        return runtimeStringWriterNew(initialCapacity: initialSize)
    }
}

@_cdecl("__kk_string_writer_to_string")
public func __kk_string_writer_to_string(_ writerRaw: Int) -> Int {
    guard let writer = runtimeStringWriterBox(from: writerRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_string_writer_to_string received invalid StringWriter handle")
    }
    // stringValue already uses the runtime's lossless UTF-16 representation.
    // The UTF-8 constructor would encode its surrogate escapes a second time.
    return runtimeMakeStringRaw(writer.stringValue())
}

private func runtimeJavaWriterBox(from raw: Int) -> (any RuntimeJavaWriter)? {
    if let buffered = runtimeBufferedWriterBox(from: raw) { return buffered }
    return runtimeStringWriterBox(from: raw)
}

private func runtimeJavaWriterOperation(_ operation: () throws -> Void) throws {
    do {
        try operation()
    } catch let failure as RuntimeKotlinThrownError {
        throw RuntimeThrownHandle(failure.thrownRaw)
    } catch let failure as RuntimeThrownHandle {
        throw failure
    } catch {
        throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
    }
}

@_cdecl("__kk_buffered_writer_write")
public func __kk_buffered_writer_write(_ writerRaw: Int, _ textRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let writer = runtimeJavaWriterBox(from: writerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_writer_write received invalid Writer handle")
        }
        guard let ptr = UnsafeMutableRawPointer(bitPattern: textRaw),
              let text = extractString(from: ptr)
        else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_writer_write received invalid text")
        }
        try runtimeJavaWriterOperation { try writer.write(text) }
        return 0
    }
}

/// Checked raw Writer range bridge for runtime-owned writer boxes. The
/// declaration/virtual slot migration installs the actual slot separately.
@_cdecl("__kk_buffered_writer_write_range")
public func __kk_buffered_writer_write_range(
    _ writerRaw: Int,
    _ bufferRaw: Int,
    _ offsetRaw: Int,
    _ lengthRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let writer = runtimeJavaWriterBox(from: writerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_writer_write_range received invalid Writer handle")
        }
        try runtimeJavaWriterOperation {
            // Java BufferedWriter checks open before range bounds. An empty
            // write cannot be used as the check: it may retry pending I/O.
            if let buffered = writer as? RuntimeBufferedWriterBox {
                try buffered.ensureOpenForWrite()
            }
            guard let array = runtimeArrayBox(from: bufferRaw) else {
                throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected CharArray buffer"))
            }
            guard offsetRaw >= 0, lengthRaw >= 0, offsetRaw <= array.count - lengthRaw else {
                throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                    message: "offset=\(offsetRaw) length=\(lengthRaw) size=\(array.count)"
                ))
            }
            guard lengthRaw > 0 else { return }
            let text = runtimeCharArrayRangeText(array, range: offsetRaw ..< offsetRaw + lengthRaw)
            try writer.write(text)
        }
        return 0
    }
}

@_cdecl("__kk_buffered_writer_new_line")
public func __kk_buffered_writer_new_line(_ writerRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let writer = runtimeBufferedWriterBox(from: writerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_writer_new_line received invalid BufferedWriter handle")
        }
        do {
            try writer.newLine()
        } catch let failure as RuntimeKotlinThrownError {
            throw RuntimeThrownHandle(failure.thrownRaw)
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
        }
        return 0
    }
}

@_cdecl("__kk_buffered_writer_flush")
public func __kk_buffered_writer_flush(_ writerRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        let writer: any RuntimeJavaWriter
        if let bufferedWriter = runtimeBufferedWriterBox(from: writerRaw) {
            writer = bufferedWriter
        } else if let stringWriter = runtimeStringWriterBox(from: writerRaw) {
            writer = stringWriter
        } else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_buffered_writer_flush received invalid Writer handle")
        }
        do {
            try writer.flush()
        } catch let failure as RuntimeKotlinThrownError {
            throw RuntimeThrownHandle(failure.thrownRaw)
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
        }
        return 0
    }
}


@_cdecl("__kk_writer_buffered_default")
public func __kk_writer_buffered_default(_ writerRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    __kk_writer_buffered(writerRaw, 8192, outThrown)
}

@_cdecl("__kk_writer_buffered")
public func __kk_writer_buffered(_ writerRaw: Int, _ bufferSizeRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if runtimeBufferedWriterBox(from: writerRaw) != nil {
            return writerRaw
        }
        guard bufferSizeRaw > 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "bufferSize must be positive"))
        }
        guard let writer = runtimeStringWriterBox(from: writerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_writer_buffered received invalid Writer handle")
        }
        return runtimeRegisterJavaWriter(
            RuntimeBufferedWriterBox(writer: writer, bufferSize: bufferSizeRaw),
            fqName: "java.io.BufferedWriter",
            parentFQName: "java.io.Writer"
        )
    }
}

@_cdecl("__kk_bytearrayinputstream_new")
public func __kk_bytearrayinputstream_new(_ bufferRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let size = runtimeArrayBox(from: bufferRaw)?.count ?? runtimeListBox(from: bufferRaw)?.count else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray/List<Int> buffer"))
        }
        return runtimeRegisterIoStream(RuntimeInputStreamBox(arrayRaw: bufferRaw, offset: 0, length: size), fqName: "java.io.ByteArrayInputStream", input: true)
    }
}

@_cdecl("__kk_bytearray_inputStream")
public func __kk_bytearray_inputStream(_ arrayRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let size = runtimeArrayBox(from: arrayRaw)?.count ?? runtimeListBox(from: arrayRaw)?.count else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray handle"))
        }
        return runtimeRegisterIoStream(RuntimeInputStreamBox(arrayRaw: arrayRaw, offset: 0, length: size), fqName: "java.io.ByteArrayInputStream", input: true)
    }
}

@_cdecl("__kk_bytearray_inputStream_range")
public func __kk_bytearray_inputStream_range(
    _ arrayRaw: Int,
    _ offsetRaw: Int,
    _ lengthRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let size = runtimeArrayBox(from: arrayRaw)?.count ?? runtimeListBox(from: arrayRaw)?.count else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray handle"))
        }
        let offset = offsetRaw
        let length = lengthRaw
        guard offset >= 0, offset <= size, length >= 0, length <= size - offset else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "offset=\(offset) length=\(length) size=\(size)"
            ))
        }
        return runtimeRegisterIoStream(RuntimeInputStreamBox(arrayRaw: arrayRaw, offset: offset, length: length), fqName: "java.io.ByteArrayInputStream", input: true)
    }
}

@_cdecl("__kk_string_byteInputStream_flat")
public func __kk_string_byteInputStream_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int
) -> Int {
    let source = runtimeStringFromFlatFields(data: data, length: length, byteCount: byteCount, hash: hash)
    return runtimeStringByteInputStream(source)
}

private func runtimeStringByteInputStream(_ source: String) -> Int {
    // Match the UTF-8 encoder used by String.toByteArray(): unpaired UTF-16
    // surrogates become '?' rather than the Unicode replacement character.
    let bytes = KotlinStringSurrogateEncoding.printableString(source).utf8.map { UInt8($0) }
    return runtimeRegisterIoStream(RuntimeInputStreamBox(data: Data(bytes), closeIsNoOp: true), fqName: "java.io.ByteArrayInputStream", input: true)
}

@_cdecl("__kk_input_stream_read")
public func __kk_input_stream_read(_ streamRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: -1) {
        if let buffered = runtimeBufferedInputStreamBox(from: streamRaw) { return try buffered.readCheckedByte() }
        if let callback = runtimeKotlinInputStream(from: streamRaw) { return callback.read(outThrown) }
        if let sequence = runtimeSequenceInputStreamBox(from: streamRaw) { return sequence.readByte(outThrown) }
        guard let stream = runtimeInputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_read received invalid InputStream handle")
        }
        let result = stream.readByte()
        runtimePropagateInputStreamError(stream, outThrown)
        return result
    }
}

func runtimeInputStreamAvailable(_ streamRaw: Int) -> Int {
    guard let stream = runtimeInputStreamBox(from: streamRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: runtimeInputStreamAvailable received invalid InputStream handle")
    }
    return stream.available()
}

@_cdecl("__kk_input_stream_skip")
public func __kk_input_stream_skip(_ streamRaw: Int, _ countRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: -1) {
        if let buffered = runtimeBufferedInputStreamBox(from: streamRaw) { return try buffered.skipChecked(countRaw) }
        if runtimeKotlinInputStream(from: streamRaw) != nil || runtimeSequenceInputStreamBox(from: streamRaw) != nil {
            var skipped = 0
            while skipped < max(0, countRaw) {
                let value = __kk_input_stream_read(streamRaw, outThrown)
                if let outThrown, outThrown.pointee != 0 { return skipped }
                if value == -1 { break }
                skipped += 1
            }
            return skipped
        }
        guard let stream = runtimeInputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_skip received invalid InputStream handle")
        }
        let result = stream.skip(countRaw)
        runtimePropagateInputStreamError(stream, outThrown)
        return result
    }
}

@_cdecl("__kk_input_stream_read_bytes")
public func __kk_input_stream_read_bytes(_ streamRaw: Int, _ bytesRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: -1) {
        let count = runtimeArrayBox(from: bytesRaw)?.count ?? runtimeListBox(from: bytesRaw)?.count
        guard let count else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray/List<Int> buffer"))
        }
        if let source = RuntimeSourceInputStream(raw: streamRaw), let array = runtimeArrayBox(from: bytesRaw), !(array is RuntimeObjectBox) {
            return source.readRangeVirtually(bytesRaw, offset: 0, count: count, outThrown: outThrown)
        }
        return __kk_input_stream_read_range(streamRaw, bytesRaw, 0, count, outThrown)
    }
}

// The receiver is not closed — `InputStream.readBytes()` mirrors JVM
// `InputStream.readAllBytes()` in that the caller is responsible for closing
// the stream (typically via `.use { it.readBytes() }`).
private func runtimeMakeIoReadByteArray(_ elements: [Int]) -> Int {
    let raw = runtimeMakeArrayRaw(elements)
    runtimeRegisterArrayType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray"))
    return raw
}

@_cdecl("__kk_input_stream_readAllBytes")
public func __kk_input_stream_readAllBytes(_ streamRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if runtimeKotlinInputStream(from: streamRaw) != nil || runtimeBufferedInputStreamBox(from: streamRaw) != nil {
            let array = RuntimeArrayBox(length: 8192)
            let raw = registerRuntimeObject(array)
            // The scratch buffer crosses into the Kotlin `(ByteArray, Int, Int)`
            // read callback, whose entry casts the argument to ByteArray — tag the
            // nominal type or the cast fails with ClassCastException (KUU-4298).
            runtimeRegisterArrayType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray"))
            var result: [Int] = []
            while true {
                let count = __kk_input_stream_read_range(streamRaw, raw, 0, array.count, outThrown)
                if let outThrown, outThrown.pointee != 0 { return 0 }
                if count == -1 { break }
                if count == 0 {
                    let byte = __kk_input_stream_read(streamRaw, outThrown)
                    if let outThrown, outThrown.pointee != 0 { return 0 }
                    if byte == -1 { break }
                    result.append(Int(Int8(truncatingIfNeeded: byte)))
                } else {
                    result.append(contentsOf: array.elements.prefix(count))
                }
            }
            return runtimeMakeIoReadByteArray(result)
        }
        if let stream = runtimeInputStreamBox(from: streamRaw) {
            let bytes = stream.readAllBytes()
            runtimePropagateInputStreamError(stream, outThrown)
            return runtimeMakeIoReadByteArray(bytes)
        }
        if let ptr = UnsafeMutableRawPointer(bitPattern: streamRaw),
           let sequenceStream = tryCast(ptr, to: RuntimeSequenceInputStreamBox.self)
        {
            let bytes = sequenceStream.readAllBytes(outThrown)
            return runtimeMakeIoReadByteArray(bytes)
        }
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_readAllBytes received invalid InputStream handle")
    }
}

@_cdecl("__kk_input_stream_mark")
public func __kk_input_stream_mark(_ streamRaw: Int, _ readLimitRaw: Int) -> Int {
    if let buffered = runtimeBufferedInputStreamBox(from: streamRaw) {
        buffered.mark(readLimit: readLimitRaw)
        return 0
    }
    if runtimeKotlinInputStream(from: streamRaw) != nil || runtimeSequenceInputStreamBox(from: streamRaw) != nil { return 0 }
    guard let stream = runtimeInputStreamBox(from: streamRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_mark received invalid InputStream handle")
    }
    stream.mark()
    return 0
}

@_cdecl("__kk_input_stream_reset")
public func __kk_input_stream_reset(_ streamRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if let buffered = runtimeBufferedInputStreamBox(from: streamRaw) {
            try buffered.resetChecked()
            return 0
        }
        if runtimeKotlinInputStream(from: streamRaw) != nil || runtimeSequenceInputStreamBox(from: streamRaw) != nil {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: "mark/reset not supported"))
        }
        guard let stream = runtimeInputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_reset received invalid InputStream handle")
        }
        if !stream.reset() {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: "mark/reset not supported"))
        }
        return 0
    }
}

@_cdecl("__kk_input_stream_mark_supported")
public func __kk_input_stream_mark_supported(_ streamRaw: Int) -> Int {
    if runtimeKotlinInputStream(from: streamRaw) != nil || runtimeSequenceInputStreamBox(from: streamRaw) != nil { return kk_box_bool(0) }
    guard let stream = runtimeInputStreamBox(from: streamRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_mark_supported received invalid InputStream handle")
    }
    return kk_box_bool(stream.markSupported() ? 1 : 0)
}

func runtimeInputStreamClose(_ streamRaw: Int) -> Int {
    guard let stream = runtimeInputStreamBox(from: streamRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: runtimeInputStreamClose received invalid InputStream handle")
    }
    stream.close()
    return 0
}

// The InputStream is not closed after copying (matching Kotlin/JVM behaviour).
@_cdecl("__kk_input_stream_copyTo")
public func __kk_input_stream_copyTo(
    _ streamRaw: Int,
    _ outStreamRaw: Int,
    _ bufferSizeRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: kk_box_long(0)) {
        guard runtimeInputStreamBox(from: streamRaw) != nil || runtimeKotlinInputStream(from: streamRaw) != nil || runtimeSequenceInputStreamBox(from: streamRaw) != nil else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_copyTo received invalid InputStream handle")
        }
        guard let outputStream = runtimeOutputStreamBox(from: outStreamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_copyTo received invalid OutputStream handle")
        }
        let bufferSize = max(1, kk_unbox_int(bufferSizeRaw))
        var totalBytesCopied: Int = 0
        let buffer = RuntimeArrayBox(length: bufferSize)
        let rawBuffer = registerRuntimeObject(buffer)
        // The scratch buffer crosses into the Kotlin `(ByteArray, Int, Int)`
        // read callback (via `__kk_input_stream_read_range` on callback-backed
        // streams such as `Source.asInputStream()`), whose entry casts the
        // argument to ByteArray — tag the nominal type or the cast fails with
        // ClassCastException (KUU-4298).
        runtimeRegisterArrayType(rawValue: rawBuffer, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray"))
        while true {
            let bytesRead = __kk_input_stream_read_range(streamRaw, rawBuffer, 0, bufferSize, outThrown)
            if let outThrown, outThrown.pointee != 0 { return kk_box_long(totalBytesCopied) }
            if bytesRead <= 0 { break }
            let chunk = Array(buffer.elements.prefix(bytesRead))
            do {
                try outputStream.writeBytes(chunk)
            } catch let error as RuntimeKotlinThrownError {
                outThrown?.pointee = error.thrownRaw
                return kk_box_long(totalBytesCopied)
            } catch {
                outThrown?.pointee = runtimeAllocateIOException(message: error.localizedDescription)
                return kk_box_long(totalBytesCopied)
            }
            totalBytesCopied += bytesRead
        }
        return kk_box_long(totalBytesCopied)
    }
}

@_cdecl("__kk_input_stream_buffered_default")
public func __kk_input_stream_buffered_default(_ streamRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    __kk_input_stream_buffered(streamRaw, 8192, outThrown)
}

@_cdecl("__kk_input_stream_buffered")
public func __kk_input_stream_buffered(_ streamRaw: Int, _ bufferSizeRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if runtimeBufferedInputStreamBox(from: streamRaw) != nil { return streamRaw }
        guard runtimeInputStreamBox(from: streamRaw) != nil || runtimeKotlinInputStream(from: streamRaw) != nil
            || runtimeSequenceInputStreamBox(from: streamRaw) != nil else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_input_stream_buffered received invalid InputStream handle")
        }
        guard bufferSizeRaw > 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Buffer size <= 0"))
        }
        guard bufferSizeRaw < Int(Int32.max) else {
            throw RuntimeThrownHandle(kk_out_of_memory_error_new())
        }
        let buffer = RuntimeArrayBox(length: bufferSizeRaw)
        let raw = registerRuntimeObject(buffer)
        let pin = kk_pin_object(raw)
        defer { _ = kk_unpin_object(pin) }
        runtimeRegisterArrayType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray"))
        return runtimeRegisterIoStream(RuntimeBufferedInputStreamBox(upstreamRaw: streamRaw, scratchRaw: raw,
            scratch: buffer), fqName: "java.io.BufferedInputStream", input: true)
    }
}

private func runtimeSequenceInputStreamBox(from raw: Int) -> RuntimeSequenceInputStreamBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeSequenceInputStreamBox.self)
}

@_cdecl("__kk_sequence_input_stream_new")
public func __kk_sequence_input_stream_new(_ firstRaw: Int, _ secondRaw: Int) -> Int {
    guard runtimeInputStreamBox(from: firstRaw) != nil || runtimeKotlinInputStream(from: firstRaw) != nil || runtimeSequenceInputStreamBox(from: firstRaw) != nil else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_sequence_input_stream_new: invalid first InputStream handle")
    }
    guard runtimeInputStreamBox(from: secondRaw) != nil || runtimeKotlinInputStream(from: secondRaw) != nil || runtimeSequenceInputStreamBox(from: secondRaw) != nil else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_sequence_input_stream_new: invalid second InputStream handle")
    }
    return runtimeRegisterIoStream(RuntimeSequenceInputStreamBox(first: firstRaw, second: secondRaw), fqName: "java.io.SequenceInputStream", input: true)
}

@_cdecl("__kk_sequence_input_stream_read")
public func __kk_sequence_input_stream_read(_ streamRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: -1) {
        guard let stream = runtimeSequenceInputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_sequence_input_stream_read received invalid SequenceInputStream handle")
        }
        return stream.readByte(outThrown)
    }
}

@_cdecl("__kk_output_stream_write_byte")
public func __kk_output_stream_write_byte(_ streamRaw: Int, _ valueRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let stream = runtimeOutputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_output_stream_write_byte received invalid OutputStream handle")
        }
        do {
            try stream.writeByte(valueRaw)
        } catch let kotlinThrown as RuntimeKotlinThrownError {
            throw RuntimeThrownHandle(kotlinThrown.thrownRaw)
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
        }
        return 0
    }
}

@_cdecl("__kk_output_stream_write_bytes")
public func __kk_output_stream_write_bytes(_ streamRaw: Int, _ bytesRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let stream = runtimeOutputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_output_stream_write_bytes received invalid OutputStream handle")
        }
        guard let bytes = runtimeByteArrayBytes(from: bytesRaw) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray/List<Int> buffer"))
        }
        do {
            try stream.write(Data(bytes))
        } catch let kotlinThrown as RuntimeKotlinThrownError {
            throw RuntimeThrownHandle(kotlinThrown.thrownRaw)
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
        }
        return 0
    }
}

@_cdecl("__kk_output_stream_flush")
public func __kk_output_stream_flush(_ streamRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let stream = runtimeOutputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_output_stream_flush received invalid OutputStream handle")
        }
        do {
            try stream.flush()
        } catch let kotlinThrown as RuntimeKotlinThrownError {
            throw RuntimeThrownHandle(kotlinThrown.thrownRaw)
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
        }
        return 0
    }
}


private func outputStreamEncoding(for charsetRaw: Int) -> String.Encoding {
    switch charsetRaw {
    case 1: .isoLatin1
    case 2: .ascii
    case 3: .utf16
    case 4: .utf16BigEndian
    case 5: .utf16LittleEndian
    case 6: .utf32
    case 7: .utf32BigEndian
    case 8: .utf32LittleEndian
    default: .utf8
    }
}

/// Subsequent writes/closes of the returned writer affect the underlying
/// stream; the original `OutputStream` handle should no longer be used directly.
@_cdecl("__kk_output_stream_bufferedWriter")
public func __kk_output_stream_bufferedWriter(_ streamRaw: Int, _ charsetRaw: Int) -> Int {
    guard let stream = runtimeOutputStreamBox(from: streamRaw), let tag = CharsetTag(rawValue: charsetRaw) else {
        fatalError("KSwiftK panic: invalid OutputStream/Charset tag")
    }
    return runtimeRegisterJavaWriter(
        RuntimeBufferedWriterBox(stream: stream, charsetTag: tag),
        fqName: "java.io.BufferedWriter",
        parentFQName: "java.io.Writer"
    )
}


private func bufferedOutputStream(_ streamRaw: Int, stream: RuntimeOutputStreamBox, capacity: Int) -> Int {
    if stream.isBufferedOutputStream { return streamRaw }
    let sink = RuntimeBufferedOutputStreamSink(downstream: stream, downstreamRaw: streamRaw, capacity: capacity)
    return runtimeRegisterIoStream(RuntimeOutputStreamBox(sink: sink), fqName: "java.io.BufferedOutputStream", input: false)
}

@_cdecl("__kk_output_stream_buffered")
public func __kk_output_stream_buffered(_ streamRaw: Int) -> Int {
    guard let stream = runtimeOutputStreamBox(from: streamRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_output_stream_buffered received invalid OutputStream handle")
    }
    return bufferedOutputStream(streamRaw, stream: stream, capacity: 8192)
}

@_cdecl("__kk_output_stream_buffered_sized")
public func __kk_output_stream_buffered_sized(_ streamRaw: Int, _ bufferSize: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let stream = runtimeOutputStreamBox(from: streamRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_output_stream_buffered_sized received invalid OutputStream handle")
        }
        if stream.isBufferedOutputStream { return streamRaw }
        guard bufferSize > 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Buffer size <= 0"))
        }
        return bufferedOutputStream(streamRaw, stream: stream, capacity: bufferSize)
    }
}


@_cdecl("__kk_kotlin_sink_output_stream")
public func __kk_kotlin_sink_output_stream(
    _ writeFnPtr: Int,
    _ writeClosureRaw: Int,
    _ flushFnPtr: Int,
    _ flushClosureRaw: Int,
    _ closeFnPtr: Int,
    _ closeClosureRaw: Int
) -> Int {
    let sink = RuntimeKotlinOutputStreamSink(
        writeFnPtr: writeFnPtr,
        writeClosureRaw: writeClosureRaw,
        flushFnPtr: flushFnPtr,
        flushClosureRaw: flushClosureRaw,
        closeFnPtr: closeFnPtr,
        closeClosureRaw: closeClosureRaw
    )
    return runtimeRegisterIoStream(
        RuntimeOutputStreamBox(sink: sink),
        fqName: "java.io.OutputStream",
        input: false
    )
}


private let kReaderCopyToDefaultBufferSize: Int = 16 * 1024

///   - Neither the receiver nor `out` is closed by this function.
///   - A non-positive `bufferSize` raises `IllegalArgumentException` to match
///     the behaviour of `kotlin.io.copyTo` on the JVM.
@_cdecl("__kk_reader_copyTo")
public func __kk_reader_copyTo(
    _ readerRaw: Int,
    _ writerRaw: Int,
    _ bufferSizeRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: kk_box_long(0)) {
        guard let source = runtimeReaderCharSource(from: readerRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_reader_copyTo received invalid Reader handle")
        }
        guard let writer = runtimeBufferedWriterBox(from: writerRaw).map({ $0 as any RuntimeJavaWriter })
            ?? runtimeStringWriterBox(from: writerRaw).map({ $0 as any RuntimeJavaWriter }) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_reader_copyTo received invalid Writer handle")
        }

        if bufferSizeRaw <= 0 {
            outThrown?.pointee = runtimeAllocateIllegalArgumentException(
                message: "bufferSize must be positive (was \(bufferSizeRaw))"
            )
            return kk_box_long(0)
        }

        if let kotlinSource = source as? RuntimeKotlinReaderCharSource {
            // UTF-16-unit path — keeps surrogate pairs together and preserves
            // the internal lone-surrogate marker encoding a scalar loop would
            // reject (KUU-4031).
            var copied: Int = 0
            var pendingUnits: [UInt16] = []
            pendingUnits.reserveCapacity(bufferSizeRaw)

            while true {
                let unit = kotlinSource.read()
                if unit < 0 {
                    break
                }
                pendingUnits.append(UInt16(truncatingIfNeeded: unit))
                copied += 1

                if pendingUnits.count >= bufferSizeRaw {
                    do {
                        try writer.write(runtimeKotlinStringFromUTF16CodeUnits(pendingUnits))
                    } catch {
                        outThrown?.pointee = runtimeAllocateIOException(message: error.localizedDescription)
                        return kk_box_long(copied)
                    }
                    pendingUnits.removeAll(keepingCapacity: true)
                }
            }

            if !pendingUnits.isEmpty {
                do {
                    try writer.write(runtimeKotlinStringFromUTF16CodeUnits(pendingUnits))
                } catch {
                    outThrown?.pointee = runtimeAllocateIOException(message: error.localizedDescription)
                    return kk_box_long(copied)
                }
            }

            if kotlinSource.thrown != 0 {
                outThrown?.pointee = kotlinSource.thrown
            }
            return kk_box_long(copied)
        }

        var copied: Int = 0
        var pending = String.UnicodeScalarView()
        pending.reserveCapacity(bufferSizeRaw)

        while true {
            let charCode = source.read()
            if charCode < 0 {
                break
            }
            guard let scalar = Unicode.Scalar(UInt32(charCode)) else {
                outThrown?.pointee = runtimeAllocateIOException(
                    message: "invalid Unicode scalar in Reader stream (code point \(charCode))"
                )
                return kk_box_long(copied)
            }
            pending.append(scalar)
            copied += 1

            if pending.count >= bufferSizeRaw {
                do {
                    try writer.write(String(pending))
                } catch {
                    outThrown?.pointee = runtimeAllocateIOException(message: error.localizedDescription)
                    return kk_box_long(copied)
                }
                pending.removeAll(keepingCapacity: true)
            }
        }

        if !pending.isEmpty {
            do {
                try writer.write(String(pending))
            } catch {
                outThrown?.pointee = runtimeAllocateIOException(message: error.localizedDescription)
                return kk_box_long(copied)
            }
        }

        return kk_box_long(copied)
    }
}

@_cdecl("__kk_reader_copyTo_default")
public func __kk_reader_copyTo_default(
    _ readerRaw: Int,
    _ writerRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    __kk_reader_copyTo(readerRaw, writerRaw, kReaderCopyToDefaultBufferSize, outThrown)
}
