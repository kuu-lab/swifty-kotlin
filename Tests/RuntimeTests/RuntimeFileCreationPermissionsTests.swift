import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import Runtime
import Testing

// Run these tests under an external umask(0) as well as a restrictive umask.
// Do not change the process-wide umask from a parallel RuntimeTests suite.
@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeFileCreationPermissionsTests {
    private func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func permissions(_ path: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
        return try #require(attributes[.posixPermissions] as? NSNumber).intValue
    }

    private func expectCloseOnExec(_ fd: Int) {
        let flags = fcntl(Int32(fd), F_GETFD, 0)
        #expect(flags >= 0 && (flags & FD_CLOEXEC) != 0)
    }

    @Test
    func runtimeFileOpenCreationPermissionsAndDescriptorInheritance() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let ioFile = root.appendingPathComponent("io")
        let channelFile = root.appendingPathComponent("channel")
        let createdFile = root.appendingPathComponent("created")
        var thrown = 0

        let fd = __kk_io_fs_open_write(runtimeMakeStringRaw(ioFile.path), 0, &thrown)
        try #require(fd >= 0 && thrown == 0)
        expectCloseOnExec(fd)
        _ = __kk_io_fs_close(fd, &thrown)
        #expect(thrown == 0)
        #expect(try permissions(ioFile) & 0o022 == 0)

        let readFD = __kk_io_fs_open_read(runtimeMakeStringRaw(ioFile.path), &thrown)
        try #require(readFD >= 0 && thrown == 0)
        expectCloseOnExec(readFD)
        _ = __kk_io_fs_close(readFD, &thrown)
        #expect(thrown == 0)

        let channel = __kk_native_filechannel_open(runtimeMakeStringRaw(channelFile.path), 2 | 8 | 32, &thrown)
        try #require(channel >= 0 && thrown == 0)
        expectCloseOnExec(channel)
        #expect(close(Int32(channel)) == 0)
        #expect(try permissions(channelFile) & 0o022 == 0)

        _ = __kk_native_nio_create_file(runtimeMakeStringRaw(createdFile.path), &thrown)
        #expect(thrown == 0)
        #expect(try permissions(createdFile) & 0o022 == 0)

        // A creation mode must not chmod a previously existing file.
        for file in [ioFile, channelFile] {
            try FileManager.default.setAttributes([.posixPermissions: 0o664], ofItemAtPath: file.path)
        }
        let existing = __kk_io_fs_open_write(runtimeMakeStringRaw(ioFile.path), 1, &thrown)
        try #require(existing >= 0 && thrown == 0)
        _ = __kk_io_fs_close(existing, &thrown)
        #expect(try permissions(ioFile) == 0o664)
        let existingChannel = __kk_native_filechannel_open(runtimeMakeStringRaw(channelFile.path), 2 | 8, &thrown)
        try #require(existingChannel >= 0 && thrown == 0)
        #expect(close(Int32(existingChannel)) == 0)
        #expect(try permissions(channelFile) == 0o664)
    }

    @Test
    func processRedirectCreatesPrivateFilesAndRetainsExistingMode() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let stdout = root.appendingPathComponent("stdout")
        let stderr = root.appendingPathComponent("stderr")
        func array(_ values: [String]) -> Int {
            let raw = kk_array_new(values.count)
            for (index, value) in values.enumerated() {
                _ = kk_array_set(raw, index, runtimeMakeStringRaw(value), nil)
            }
            return raw
        }
        let command = runtimeMakeStringRaw(["/bin/sh", "-c", "printf out; printf err >&2"].joined(separator: "\0"))
        func run(append: Bool) throws {
            let kind = append ? "A" : "W"
            let redirects = array(["D", kind + stdout.path, kind + stderr.path])
            let handle = __kk_process_start_full(command, runtimeNullSentinelInt, runtimeNullSentinelInt, redirects, 0)
            try #require(handle != 0)
            let finished = __kk_process_wait_for_timeout(handle, 5_000_000_000)
            if finished != 1 { __kk_process_destroy_forcibly(handle) }
            try #require(finished == 1)
            #expect(__kk_process_wait_for(handle) == 0)
        }

        try run(append: false)
        #expect(try Data(contentsOf: stdout) == Data("out".utf8))
        #expect(try Data(contentsOf: stderr) == Data("err".utf8))
        #expect(try permissions(stdout) & 0o077 == 0)
        #expect(try permissions(stderr) & 0o077 == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o664], ofItemAtPath: stdout.path)
        try run(append: true)
        #expect(try Data(contentsOf: stdout) == Data("outout".utf8))
        #expect(try Data(contentsOf: stderr) == Data("errerr".utf8))
        #expect(try permissions(stdout) == 0o664)
    }
}
