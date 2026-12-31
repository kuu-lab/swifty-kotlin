import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import Runtime
import Testing

private func fixture() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func canonicalPath(_ path: String) -> String? {
    guard let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeIoFileSystemTests {
    @Test func metadataFollowsLinksAndReportsFileByteSize() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("file")
        try Data("héllo".utf8).write(to: file)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: file.path)
        let metadata = __kk_io_fs_metadata(runtimeMakeStringRaw(link.path))
        #expect(kk_array_get(metadata, 0, nil) == 1)
        #expect(kk_array_get(metadata, 1, nil) == 0)
        #expect(kk_array_get(metadata, 2, nil) == 6)
        let directory = __kk_io_fs_metadata(runtimeMakeStringRaw(root.path))
        #expect(kk_array_get(directory, 0, nil) == 0)
        #expect(kk_array_get(directory, 1, nil) == 1)
        #expect(kk_array_get(directory, 2, nil) == -1)
        #expect(__kk_io_fs_metadata(runtimeMakeStringRaw(file.path + "/child")) == runtimeNullSentinelInt)
        #expect(__kk_io_fs_exists(runtimeMakeStringRaw(link.path)) == 1)
        var thrown = 123
        let resolved = __kk_io_fs_resolve(runtimeMakeStringRaw(link.path), &thrown)
        #expect(thrown == 0)
        // URL.resolvingSymlinksInPath() can retain /var on macOS while the runtime resolver uses realpath().
        let expected = try #require(canonicalPath(file.path))
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: resolved)) == expected)
    }

    @Test func deleteIsNonRecursiveAndHonorsMustExist() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let child = root.appendingPathComponent("child")
        try Data([1]).write(to: child)
        var thrown = 0
        _ = __kk_io_fs_delete(runtimeMakeStringRaw(root.path), 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
        #expect(FileManager.default.fileExists(atPath: child.path))
        _ = __kk_io_fs_delete(runtimeMakeStringRaw(child.path), 1, &thrown)
        #expect(thrown == 0)
        _ = __kk_io_fs_delete(runtimeMakeStringRaw(child.path), 0, &thrown)
        #expect(thrown == 0)
        _ = __kk_io_fs_delete(runtimeMakeStringRaw(child.path), 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
        _ = __kk_io_fs_delete(runtimeMakeStringRaw(root.path), 1, &thrown)
        #expect(thrown == 0)
    }

    @Test func createDirectoriesRejectsFilesAndMustCreateCollisions() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("a/b")
        var thrown = 0
        _ = __kk_io_fs_create_directories(runtimeMakeStringRaw(nested.path), 0, &thrown)
        #expect(thrown == 0)
        _ = __kk_io_fs_create_directories(runtimeMakeStringRaw(nested.path), 0, &thrown)
        #expect(thrown == 0)
        _ = __kk_io_fs_create_directories(runtimeMakeStringRaw(nested.path), 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
        let file = root.appendingPathComponent("file")
        try Data().write(to: file)
        for path in [file.path, file.path + "/child"] {
            _ = __kk_io_fs_create_directories(runtimeMakeStringRaw(path), 0, &thrown)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
        }
    }

    @Test func atomicMoveReplacesDestinationAndReportsMissingSource() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        let destination = root.appendingPathComponent("destination")
        try Data([1, 2, 3]).write(to: source)
        try Data([9]).write(to: destination)
        var thrown = 0
        _ = __kk_io_fs_atomic_move(runtimeMakeStringRaw(source.path), runtimeMakeStringRaw(destination.path), &thrown)
        #expect(thrown == 0)
        #expect(try Data(contentsOf: destination) == Data([1, 2, 3]))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        _ = __kk_io_fs_atomic_move(runtimeMakeStringRaw(source.path), runtimeMakeStringRaw(destination.path), &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
        _ = __kk_io_fs_atomic_move(runtimeMakeStringRaw(destination.path), runtimeMakeStringRaw(source.path + "/child"), &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
    }

    @Test func listAndResolveDistinguishMissingPathsFromFiles() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("file")
        try Data().write(to: file)
        var thrown = 0
        let children = __kk_io_fs_list(runtimeMakeStringRaw(root.path), &thrown)
        #expect(thrown == 0)
        #expect(kk_list_size(children) == 1)
        let child = kk_list_get(children, 0, &thrown)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: child)) == "file")
        _ = __kk_io_fs_list(runtimeMakeStringRaw(file.path), &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
        let missing = runtimeMakeStringRaw(root.appendingPathComponent("missing").path)
        #expect(__kk_io_fs_exists(missing) == 0)
        #expect(__kk_io_fs_metadata(missing) == runtimeNullSentinelInt)
        _ = __kk_io_fs_list(missing, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
        _ = __kk_io_fs_resolve(missing, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
    }

    @Test func openWriteAndReadRoundTripBytesAndHonorAppend() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("data.bin")
        var thrown = 0

        let writeFd = __kk_io_fs_open_write(runtimeMakeStringRaw(file.path), 0, &thrown)
        #expect(thrown == 0)
        #expect(writeFd >= 0)
        let payload = kk_array_new(4)
        for (index, value) in [Int(0x41), 0, -1, Int(0x7F)].enumerated() {
            _ = kk_array_set(payload, index, value, &thrown)
        }
        _ = __kk_io_fs_write(writeFd, payload, 0, 4, &thrown)
        #expect(thrown == 0)
        _ = __kk_io_fs_close(writeFd, &thrown)
        #expect(thrown == 0)
        #expect(try Data(contentsOf: file) == Data([0x41, 0x00, 0xFF, 0x7F]))

        // append = 0 truncates; append = 1 extends.
        let truncateFd = __kk_io_fs_open_write(runtimeMakeStringRaw(file.path), 0, &thrown)
        #expect(thrown == 0)
        _ = __kk_io_fs_close(truncateFd, &thrown)
        #expect(try Data(contentsOf: file).isEmpty)
        let appendFd = __kk_io_fs_open_write(runtimeMakeStringRaw(file.path), 1, &thrown)
        #expect(thrown == 0)
        _ = __kk_io_fs_write(appendFd, payload, 0, 4, &thrown)
        _ = __kk_io_fs_close(appendFd, &thrown)
        #expect(try Data(contentsOf: file) == Data([0x41, 0x00, 0xFF, 0x7F]))

        let readFd = __kk_io_fs_open_read(runtimeMakeStringRaw(file.path), &thrown)
        #expect(thrown == 0)
        #expect(readFd >= 0)
        let destination = kk_array_new(8)
        let readCount = __kk_io_fs_read(readFd, destination, 0, 8, &thrown)
        #expect(thrown == 0)
        #expect(readCount == 4)
        for (index, value) in [Int(0x41), 0, -1, Int(0x7F)].enumerated() {
            #expect(kk_array_get(destination, index, &thrown) == value)
        }
        // EOF yields 0 bytes; a zero-length request also yields 0 without error.
        #expect(__kk_io_fs_read(readFd, destination, 0, 8, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_io_fs_read(readFd, destination, 4, 0, &thrown) == 0)
        _ = __kk_io_fs_close(readFd, &thrown)
        #expect(thrown == 0)
    }

    @Test(arguments: [false, true])
    func byteTransferPreservesOffsetsSignedBytesAndListUnboxing(useList: Bool) throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("transfer")
        func storage(_ values: [Int]) -> Int {
            if useList {
                return registerRuntimeObject(RuntimeListBox(elements: values.map(kk_box_int)))
            }
            let raw = kk_array_new(values.count)
            for (index, value) in values.enumerated() {
                _ = kk_array_set(raw, index, value, nil)
            }
            return raw
        }
        let source = storage([11, 0, 0x1FF, -128, 0x41, 22])
        var thrown = 0
        let writeFd = __kk_io_fs_open_write(runtimeMakeStringRaw(file.path), 0, &thrown)
        try #require(writeFd >= 0 && thrown == 0)
        do {
            defer { _ = __kk_io_fs_close(writeFd, nil) }
            #expect(__kk_io_fs_write(writeFd, source, 1, 4, &thrown) == 0)
            #expect(thrown == 0)
            #expect(__kk_io_fs_write(writeFd, source, Int.max, 0, &thrown) == 0)
            #expect(thrown == 0)
        }
        #expect(try Data(contentsOf: file) == Data([0, 0xFF, 0x80, 0x41]))

        let destination = storage([77, 77, 77, 77, 77, 77])
        let readFd = __kk_io_fs_open_read(runtimeMakeStringRaw(file.path), &thrown)
        try #require(readFd >= 0 && thrown == 0)
        defer { _ = __kk_io_fs_close(readFd, nil) }
        #expect(__kk_io_fs_read(readFd, destination, 1, 4, &thrown) == 4)
        #expect(thrown == 0)
        let expected = [77, 0, -1, -128, 0x41, 77]
        if useList {
            let list = try #require(runtimeListBox(from: destination))
            #expect((0..<list.count).map { kk_unbox_int(list[$0]) } == expected)
        } else {
            #expect((0..<expected.count).map { kk_array_get(destination, $0, nil) } == expected)
        }
        #expect(__kk_io_fs_read(readFd, destination, 1, 4, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_io_fs_read(readFd, destination, Int.max, 0, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func overflowingByteRangesThrowWithoutReadingOrWriting() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        let destination = root.appendingPathComponent("destination")
        try Data([0x41]).write(to: source)
        var thrown = 0
        let readFd = __kk_io_fs_open_read(runtimeMakeStringRaw(source.path), &thrown)
        try #require(readFd >= 0 && thrown == 0)
        defer { _ = __kk_io_fs_close(readFd, nil) }
        let writeFd = __kk_io_fs_open_write(runtimeMakeStringRaw(destination.path), 0, &thrown)
        try #require(writeFd >= 0 && thrown == 0)
        defer { _ = __kk_io_fs_close(writeFd, nil) }
        let array = kk_array_new(4)
        let list = registerRuntimeObject(RuntimeListBox(elements: [0, 0, 0, 0]))
        for raw in [array, list] {
            for (offset, count) in [(Int.max - 4, 16), (Int.max, Int.max), (-1, 1), (1, Int.max)] {
                _ = __kk_io_fs_read(readFd, raw, offset, count, &thrown)
                #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
                _ = __kk_io_fs_write(writeFd, raw, offset, count, &thrown)
                #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
            }
        }
        // Invalid calls must not consume input or write any output.
        #expect(__kk_io_fs_read(readFd, array, 0, 1, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_array_get(array, 0, &thrown) == 0x41)
        #expect(try Data(contentsOf: destination).isEmpty)
        #expect(__kk_io_fs_read(readFd, array, Int.max, 0, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func largeReadReturnsBoundedChunksAndPreservesOffsetsAndEOF() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("data")
        let chunk = 64 * 1024
        let data = Data(repeating: 0x41, count: chunk) + Data([0xFF, 0x42, 0])
        try data.write(to: file)
        var thrown = 0
        let fd = __kk_io_fs_open_read(runtimeMakeStringRaw(file.path), &thrown)
        try #require(fd >= 0 && thrown == 0)
        defer { _ = __kk_io_fs_close(fd, nil) }
        let destination = kk_array_new(data.count + 4)
        _ = kk_array_set(destination, 0, 99, &thrown)
        _ = kk_array_set(destination, data.count + 2, 77, &thrown)
        #expect(__kk_io_fs_read(fd, destination, 2, data.count, &thrown) == chunk)
        #expect(thrown == 0)
        #expect(kk_array_get(destination, 0, &thrown) == 99)
        #expect(kk_array_get(destination, 2, &thrown) == 0x41)
        #expect(kk_array_get(destination, chunk + 1, &thrown) == 0x41)
        #expect(__kk_io_fs_read(fd, destination, chunk + 2, 3, &thrown) == 3)
        #expect(thrown == 0)
        #expect(kk_array_get(destination, chunk + 2, &thrown) == -1)
        #expect(kk_array_get(destination, chunk + 3, &thrown) == 0x42)
        #expect(kk_array_get(destination, chunk + 4, &thrown) == 0)
        #expect(kk_array_get(destination, data.count + 2, &thrown) == 77)
        #expect(__kk_io_fs_read(fd, destination, 2, data.count, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func fileFailuresRetainOperationAndCapturedErrnoMessage() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let missing = root.appendingPathComponent("missing")
        let file = root.appendingPathComponent("file")
        try Data([65]).write(to: file)
        let absent = runtimeMakeStringRaw(missing.path)
        var thrown = 0
        let notFound = String(cString: strerror(ENOENT))
        _ = __kk_io_fs_delete(absent, 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "Delete failed for \(missing.path): \(notFound)")
        _ = __kk_io_fs_list(absent, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "Directory lookup failed for \(missing.path): \(notFound)")
        _ = __kk_io_fs_resolve(absent, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "Resolve failed for \(missing.path): \(notFound)")
        _ = __kk_io_fs_open_read(absent, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "Open failed for \(missing.path): \(notFound)")
        let fd = __kk_io_fs_open_read(runtimeMakeStringRaw(file.path), &thrown)
        try #require(fd >= 0 && thrown == 0)
        defer { _ = __kk_io_fs_close(fd, nil) }
        let scratch = runtimeMakeArrayRaw([90])
        _ = __kk_io_fs_write(fd, scratch, 0, 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "Write failed: \(String(cString: strerror(EBADF)))")
        #expect(try Data(contentsOf: file) == Data([65]))
        _ = __kk_io_fs_read(-1, scratch, 0, 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.message == "Stream Closed")
    }

    @Test func openFailuresThrowFileNotFoundAndClosedDescriptorsThrowIOException() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        var thrown = 0
        let missing = runtimeMakeStringRaw(root.appendingPathComponent("missing").path)
        #expect(__kk_io_fs_open_read(missing, &thrown) == -1)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
        // Directories are rejected at open, matching JVM FileInputStream/FileOutputStream.
        #expect(__kk_io_fs_open_read(runtimeMakeStringRaw(root.path), &thrown) == -1)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
        #expect(__kk_io_fs_open_write(runtimeMakeStringRaw(root.path), 0, &thrown) == -1)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
        let orphaned = runtimeMakeStringRaw(root.appendingPathComponent("no/such/dir/file").path)
        #expect(__kk_io_fs_open_write(orphaned, 0, &thrown) == -1)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")

        let file = root.appendingPathComponent("file")
        try Data([1]).write(to: file)
        let fd = __kk_io_fs_open_read(runtimeMakeStringRaw(file.path), &thrown)
        #expect(thrown == 0)
        #expect(fd >= 0)
        _ = __kk_io_fs_close(fd, &thrown)
        #expect(thrown == 0)
        let scratch = kk_array_new(1)
        _ = __kk_io_fs_read(-1, scratch, 0, 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
        _ = __kk_io_fs_write(-1, scratch, 0, 1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
        _ = __kk_io_fs_close(-1, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
    }
}

// Run these tests under an external umask(0) as well as a restrictive umask.
// Do not change the process-wide umask from a parallel RuntimeTests suite.
@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeFileCreationPermissionsTests {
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
    func processRedirectReadsFileAndRejectsMalformedDirections() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let input = root.appendingPathComponent("input")
        let output = root.appendingPathComponent("output")
        let bytes = Data([0x00, 0x41, 0xFF, 0x0A])
        try bytes.write(to: input)
        let command = runtimeMakeStringRaw("/bin/cat")
        func start(_ specs: [String]) -> Int {
            let redirects = kk_array_new(specs.count)
            for (index, spec) in specs.enumerated() {
                _ = kk_array_set(redirects, index, runtimeMakeStringRaw(spec), nil)
            }
            return __kk_process_start_full(command, runtimeNullSentinelInt, runtimeNullSentinelInt, redirects, 0)
        }

        let handle = start(["R" + input.path, "W" + output.path, "D"])
        try #require(handle != 0)
        let finished = __kk_process_wait_for_timeout(handle, 5_000_000_000)
        if finished != 1 { __kk_process_destroy_forcibly(handle) }
        try #require(finished == 1)
        #expect(__kk_process_wait_for(handle) == 0)
        #expect(try Data(contentsOf: output) == bytes)

        for specs in [
            ["R", "W" + output.path, "D"],
            ["D", "W", "D"],
            ["D", "A", "D"],
            ["W" + input.path, "D", "D"],
            ["A" + input.path, "D", "D"],
            ["D", "R" + input.path, "D"],
        ] {
            let unexpected = start(specs)
            if unexpected != 0 { __kk_process_destroy_forcibly(unexpected) }
            #expect(unexpected == 0)
        }
        #expect(try Data(contentsOf: input) == bytes)
        #expect(try Data(contentsOf: output) == bytes)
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
