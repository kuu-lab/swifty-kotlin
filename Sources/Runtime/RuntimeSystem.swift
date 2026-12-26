import Dispatch
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

private let runtimeSystemProperties: [String: String] = {
    let processInfo = ProcessInfo.processInfo
    let version = processInfo.operatingSystemVersion
    let osVersion = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    let kotlinVersion = "\(kotlinTargetVersion.major).\(kotlinTargetVersion.minor).\(kotlinTargetVersion.patch)"
    let littleEndian: Bool = {
        var value: UInt32 = 0x0102_0304
        return withUnsafeBytes(of: &value) { $0.first == 0x04 }
    }()

    return [
        "java.vm.name": "KSwiftK Native Runtime",
        "java.version": kotlinVersion,
        "java.class.path": "",
        "sun.java.command": processInfo.arguments.joined(separator: " "),
        "sun.arch.data.model": String(Int.bitWidth),
        "sun.cpu.endian": littleEndian ? "little" : "big",
        "os.name": runtimeSystemOsName,
        "os.version": osVersion,
        "os.arch": runtimeSystemCpuArchitecture,
        "user.name": NSUserName(),
        "user.home": FileManager.default.homeDirectoryForCurrentUser.path,
        "user.dir": FileManager.default.currentDirectoryPath,
        "java.io.tmpdir": FileManager.default.temporaryDirectory.path,
        "file.separator": runtimeSystemFileSeparator,
        "path.separator": runtimeSystemPathSeparator,
        "line.separator": runtimeSystemLineSeparator,
    ]
}()

final class RuntimeSystemPropertyState: @unchecked Sendable {
    private let lock = NSLock()
    // Java String keys compare exact UTF-16 code units, not Swift's
    // canonically equivalent grapheme clusters.
    private var overrides: [[UInt16]: String] = [:]
    private var cleared: Set<[UInt16]> = []

    func value(_ propertyKey: [UInt16], propertyName: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return currentValueLocked(propertyKey, propertyName: propertyName)
    }

    func set(_ propertyKey: [UInt16], propertyName: String, value: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let previous = currentValueLocked(propertyKey, propertyName: propertyName)
        overrides[propertyKey] = value
        cleared.remove(propertyKey)
        return previous
    }

    func clear(_ propertyKey: [UInt16], propertyName: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let previous = currentValueLocked(propertyKey, propertyName: propertyName)
        overrides.removeValue(forKey: propertyKey)
        cleared.insert(propertyKey)
        return previous
    }

    /// Call while holding lock; preserve Java's exact UTF-16 state keys.
    private func currentValueLocked(_ propertyKey: [UInt16], propertyName: String) -> String? {
        if cleared.contains(propertyKey) {
            nil
        } else {
            overrides[propertyKey]
                ?? runtimeSystemProperties[propertyName]
                ?? ProcessInfo.processInfo.environment[propertyName]
        }
    }
}

private let runtimeSystemPropertyState = RuntimeSystemPropertyState()

private let runtimeSystemEnvironmentEntries: [(key: String, value: String)] =
    ProcessInfo.processInfo.environment
        .sorted { $0.key < $1.key }
        .map { (key: $0.key, value: $0.value) }

private let runtimeSystemOsName: String = {
#if os(macOS)
    "Mac OS X"
#elseif os(iOS)
    "iOS"
#elseif os(tvOS)
    "tvOS"
#elseif os(watchOS)
    "watchOS"
#elseif os(Linux)
    "Linux"
#elseif os(Windows)
    "Windows"
#elseif os(Android)
    "Android"
#elseif os(WASI)
    "WASI"
#else
    "Unknown"
#endif
}()

private let runtimeSystemCpuArchitecture: String = {
#if arch(x86_64)
    "x86_64"
#elseif arch(i386)
    "x86"
#elseif arch(arm64)
    "aarch64"
#elseif arch(arm)
    "arm"
#elseif arch(wasm32)
    "wasm32"
#else
    "unknown"
#endif
}()

private let runtimeSystemFileSeparator: String = {
#if os(Windows)
    "\\"
#else
    "/"
#endif
}()

private let runtimeSystemPathSeparator: String = {
#if os(Windows)
    ";"
#else
    ":"
#endif
}()

private let runtimeSystemLineSeparator: String = {
#if os(Windows)
    "\r\n"
#else
    "\n"
#endif
}()

@_cdecl("__kk_system_exitProcess")
public func __kk_system_exitProcess(_ status: Int) -> Never {
    exit(Int32(status))
}

@_cdecl("__kk_system_getProperty")
public func __kk_system_getProperty(_ propertyNameRaw: Int) -> Int {
    guard let propertyName = runtimeStringFromRaw(propertyNameRaw) else {
        return runtimeNullSentinelInt
    }
    let propertyKey = runtimeKotlinStringUTF16CodeUnits(propertyName)
    let value = runtimeSystemPropertyState.value(propertyKey, propertyName: propertyName)
    guard let value else { return runtimeNullSentinelInt }
    return runtimeMakeStringRaw(value)
}

@_cdecl("__kk_system_setProperty")
public func __kk_system_setProperty(_ propertyNameRaw: Int, _ valueRaw: Int) -> Int {
    guard let propertyName = runtimeStringFromRaw(propertyNameRaw),
          let value = runtimeStringFromRaw(valueRaw)
    else {
        return runtimeNullSentinelInt
    }

    let propertyKey = runtimeKotlinStringUTF16CodeUnits(propertyName)
    let previous = runtimeSystemPropertyState.set(propertyKey, propertyName: propertyName, value: value)

    guard let previous else { return runtimeNullSentinelInt }
    return runtimeMakeStringRaw(previous)
}

@_cdecl("__kk_system_clearProperty")
public func __kk_system_clearProperty(_ propertyNameRaw: Int) -> Int {
    guard let propertyName = runtimeStringFromRaw(propertyNameRaw) else {
        return runtimeNullSentinelInt
    }

    let propertyKey = runtimeKotlinStringUTF16CodeUnits(propertyName)
    let previous = runtimeSystemPropertyState.clear(propertyKey, propertyName: propertyName)

    guard let previous else { return runtimeNullSentinelInt }
    return runtimeMakeStringRaw(previous)
}

@_cdecl("__kk_system_getenv")
public func __kk_system_getenv(_ variableNameRaw: Int) -> Int {
    guard let variableName = runtimeStringFromRaw(variableNameRaw) else {
        return runtimeNullSentinelInt
    }
    let units = runtimeKotlinStringUTF16CodeUnits(variableName)
    let decodedName = String(decoding: units, as: UTF16.self)
    // Decode losslessly representable host names; retain the previous
    // lookup behavior for malformed UTF-16 (a separate host contract).
    let hostName = decodedName.utf16.elementsEqual(units) ? decodedName : variableName
    guard let value = ProcessInfo.processInfo.environment[hostName] else {
        return runtimeNullSentinelInt
    }
    return runtimeMakeUTF8StringRaw(value)
}

@_cdecl("__kk_system_envCount")
public func __kk_system_envCount() -> Int {
    runtimeSystemEnvironmentEntries.count
}

@_cdecl("__kk_system_envKeyAt")
public func __kk_system_envKeyAt(_ index: Int) -> Int {
    guard runtimeSystemEnvironmentEntries.indices.contains(index) else {
        return runtimeNullSentinelInt
    }
    return runtimeMakeUTF8StringRaw(runtimeSystemEnvironmentEntries[index].key)
}

@_cdecl("__kk_system_envValueAt")
public func __kk_system_envValueAt(_ index: Int) -> Int {
    guard runtimeSystemEnvironmentEntries.indices.contains(index) else {
        return runtimeNullSentinelInt
    }
    return runtimeMakeUTF8StringRaw(runtimeSystemEnvironmentEntries[index].value)
}

@_cdecl("__kk_system_currentTimeMillis")
public func __kk_system_currentTimeMillis() -> Int {
    Int(Date().timeIntervalSince1970 * 1000)
}

@_cdecl("__kk_system_getTimeMillis")
public func __kk_system_getTimeMillis() -> Int {
    __kk_system_currentTimeMillis()
}

@_cdecl("__kk_system_nanoTime")
public func __kk_system_nanoTime() -> Int {
    Int(clamping: DispatchTime.now().uptimeNanoseconds)
}

@_cdecl("__kk_system_getTimeMicros")
public func __kk_system_getTimeMicros() -> Int {
    __kk_system_nanoTime() / 1_000
}

@_cdecl("__kk_system_getTimeNanos")
public func __kk_system_getTimeNanos() -> Int {
    __kk_system_nanoTime()
}

private let processStartNanosValue: Int = Int(clamping: DispatchTime.now().uptimeNanoseconds)

@_cdecl("__kk_system_process_start_nanos")
public func __kk_system_process_start_nanos() -> Int {
    processStartNanosValue
}
