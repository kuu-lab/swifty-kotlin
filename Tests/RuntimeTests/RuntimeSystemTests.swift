#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite
struct RuntimeSystemTests {
    @Test
    func implicitExecutableLookupSkipsEmptyAndRelativePATHEntries() throws {
        let fileManager = FileManager.default
        let name = "kswiftk-path-" + UUID().uuidString
        let current = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent(name)
        try Data("#!/bin/sh\n".utf8).write(to: current, options: .withoutOverwriting)
        defer { try? fileManager.removeItem(at: current) }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: current.path)
        #expect(fileManager.isExecutableFile(atPath: current.path))

        // Supply PATH directly to avoid mutating the process-wide environment.
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: ":/usr/bin") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: "/usr/bin:") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: "::") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: ".:/usr/bin") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: "./:/usr/bin") == nil)
        #expect(runtimeProcessExecutablePath("./\(name)", pathEnvironment: "") == "./\(name)")

        let absoluteDirectory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fileManager.createDirectory(at: absoluteDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: absoluteDirectory) }
        let absolute = absoluteDirectory.appendingPathComponent(name)
        try fileManager.copyItem(at: current, to: absolute)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: ":.:\(absoluteDirectory.path):") == absolute.path)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: absoluteDirectory.path) == absolute.path)
    }

    @Test
    func testProcessStartNanosIsNotInFutureAndStableAcrossCalls() {
        let first = __kk_system_process_start_nanos()
        let now = __kk_system_nanoTime()
        let second = __kk_system_process_start_nanos()

        #expect(first > 0)
        #expect(first <= now, "processStartNanos should not be later than nanoTime.")
        #expect(first == second, "processStartNanos should remain stable across repeated calls.")
    }
}

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeSystemPropertyLookupTests {
    @Test func propertyLookupPreservesPreviousValueAndMissingState() {
        let name = runtimeMakeUTF8StringRaw("kswiftk.test.property.lookup." + UUID().uuidString)
        let empty = runtimeMakeUTF8StringRaw("")
        let value = runtimeMakeUTF8StringRaw("replacement")
        defer { _ = __kk_system_clearProperty(name) }

        #expect(__kk_system_getProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_setProperty(name, empty) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(name)) == "")
        #expect(runtimeStringFromRaw(__kk_system_setProperty(name, value)) == "")
        #expect(runtimeStringFromRaw(__kk_system_clearProperty(name)) == "replacement")
        #expect(__kk_system_getProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_clearProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_setProperty(name, value) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(name)) == "replacement")
    }

    @Test func builtInAndEnvironmentFallbacksRemainAvailable() {
        let vmName = runtimeMakeUTF8StringRaw("java.vm.name")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(vmName)) == "KSwiftK Native Runtime")
        let path = runtimeMakeUTF8StringRaw("PATH")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(path)) == ProcessInfo.processInfo.environment["PATH"])
    }
}
@Suite
struct RuntimeSystemPropertyStateTests {
    @Test func independentOwnersPreserveFallbackAndTombstones() {
        let first = RuntimeSystemPropertyState()
        let second = RuntimeSystemPropertyState()
        let name = "java.vm.name"
        let key = Array(name.utf16)
        let builtIn = "KSwiftK Native Runtime"

        #expect(first.value(key, propertyName: name) == builtIn)
        #expect(second.value(key, propertyName: name) == builtIn)
        #expect(first.set(key, propertyName: name, value: "") == builtIn)
        #expect(second.value(key, propertyName: name) == builtIn)
        #expect(first.clear(key, propertyName: name) == "")
        #expect(first.value(key, propertyName: name) == nil)
        #expect(first.clear(key, propertyName: name) == nil)
        #expect(first.set(key, propertyName: name, value: "local") == nil)
        #expect(first.value(key, propertyName: name) == "local")
        #expect(second.value(key, propertyName: name) == builtIn)

        let path = "PATH"
        let pathKey = Array(path.utf16)
        let host = ProcessInfo.processInfo.environment[path]
        #expect(first.value(pathKey, propertyName: path) == host)
        #expect(first.clear(pathKey, propertyName: path) == host)
        #expect(first.value(pathKey, propertyName: path) == nil)
        #expect(second.value(pathKey, propertyName: path) == host)
    }

    @Test func independentOwnersPreserveExactUTF16Keys() {
        let first = RuntimeSystemPropertyState()
        let second = RuntimeSystemPropertyState()
        let prefix = "kswiftk.test.state." + UUID().uuidString
        let composed = prefix + "\u{00e9}"
        let decomposed = prefix + "e\u{0301}"
        let composedKey = Array(composed.utf16)
        let decomposedKey = Array(decomposed.utf16)
        #expect(composed == decomposed)
        #expect(composedKey != decomposedKey)
        #expect(first.set(composedKey, propertyName: composed, value: "first") == nil)
        #expect(first.set(decomposedKey, propertyName: decomposed, value: "second") == nil)
        #expect(second.value(composedKey, propertyName: composed) == nil)
        #expect(first.clear(composedKey, propertyName: composed) == "first")
        #expect(first.value(composedKey, propertyName: composed) == nil)
        #expect(first.value(decomposedKey, propertyName: decomposed) == "second")
        #expect(second.set(composedKey, propertyName: composed, value: "other") == nil)
        #expect(second.value(composedKey, propertyName: composed) == "other")
        #expect(first.value(composedKey, propertyName: composed) == nil)
    }
}
#endif
