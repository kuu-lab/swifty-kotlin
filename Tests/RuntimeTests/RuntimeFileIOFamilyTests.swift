import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeFileIOTests {
    @Test func fileConstructorsNormalizeUnixSeparatorsWithoutResolvingDots() {
        for (input, expected) in [
            ("", ""), ("/", "/"), ("///", "/"), ("a//b///", "a/b"),
            ("//a/../b/./", "/a/../b/."), ("a\\b/", "a\\b"),
            ("a/\u{0301}//", "a/\u{0301}"), ("a/😀//", "a/😀"),
        ] {
            let raw = __kk_file_new(runtimeStringRaw(input))
            #expect(readString(__kk_file_path(raw)) == expected)
        }
        for (parent, child, expected) in [
            ("", "", "/"), ("", "child", "/child"), ("a//", "/b///", "a/b"),
            ("/", "//b/", "/b"), ("a", "/", "a"), ("a/", "", "a"),
            ("a//", "../b", "a/../b"), ("a", "/\u{0301}", "a/\u{0301}"),
        ] {
            let raw = __kk_file_new_parent_child(runtimeStringRaw(parent), runtimeStringRaw(child))
            #expect(readString(__kk_file_path(raw)) == expected)
        }
    }

    @Test func fileConstructorsKeepExistingUnicodeDecodingWithoutFileAccess() {
        // The runtime String retains isolated UTF-16 surrogates, while File
        // paths project them to Unicode text. Embedded NUL remains lexical.
        let malformed = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits([65, 0xD800, 0, 66]))
        let expected = "A\u{FFFD}\0B"
        #expect(readString(__kk_file_path(__kk_file_new(malformed))) == expected)
        #expect(readString(__kk_file_path(__kk_file_new_parent_child(malformed, runtimeStringRaw("child"))))
            == expected + "/child")
        #expect(readString(__kk_file_path(__kk_file_new_parent_child(runtimeStringRaw("parent"), malformed)))
            == "parent/" + expected)
    }

    @Test func testReadTextReturnsUtf8Contents() throws {
        let fileURL = try makeTempFile(contents: "alpha\nbeta")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let fileRaw = runtimeTestFileHandle(fileURL.path)
        var thrown = 0
        let textRaw = __kk_file_readText(fileRaw, __kk_charset_utf_8(), &thrown)

        #expect(thrown == 0)
        #expect(readString(textRaw) == "alpha\nbeta")
    }

    @Test func testReadTextUtf8UsesJvmReplacementGroupingAndPreservesBom() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let fileRaw = runtimeTestFileHandle(fileURL.path)
        let cases: [([UInt8], [UInt16])] = [
            ([], []),
            ([65, 10, 66], [65, 10, 66]),
            ([0xef, 0xbb, 0xbf, 65], [0xfeff, 65]),
            ([0xed, 0xa0, 0x80, 65], [0xfffd, 65]),
            ([0xe2, 0x82, 65], [0xfffd, 65]),
            ([0xf0, 0x9f, 0x92], [0xfffd]),
            ([0xe0, 0x80, 0x80], [0xfffd, 0xfffd, 0xfffd]),
            ([0xc0, 0xaf], [0xfffd, 0xfffd]),
            ([0x80, 0xff], [0xfffd, 0xfffd]),
            ([0xee, 0xa0, 0x80, 0xee, 0x80, 0x80, 0xf0, 0x9f, 0x98, 0x80],
             [0xe800, 0xe000, 0xd83d, 0xde00]),
        ]
        for (bytes, expected) in cases {
            try Data(bytes).write(to: fileURL)
            var thrown = 0
            let textRaw = __kk_file_readText(fileRaw, __kk_charset_utf_8(), &thrown)
            #expect(thrown == 0, "bytes=\(bytes)")
            #expect(runtimeStringUTF16CodeUnits(textRaw) == expected, "bytes=\(bytes)")
        }
        try FileManager.default.removeItem(at: fileURL)
        var thrown = 0
        _ = __kk_file_readText(fileRaw, __kk_charset_utf_8(), &thrown)
        #expect(thrown != 0)
    }

    @Test func testReadTextUsesSpecifiedCharset() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([0x63, 0x61, 0x66, 0xe9]).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let fileRaw = runtimeTestFileHandle(fileURL.path)
        var thrown = 0
        let textRaw = __kk_file_readText(fileRaw, __kk_charset_iso_8859_1(), &thrown)

        #expect(thrown == 0)
        #expect(readString(textRaw) == "café")
    }

    @Test func testStringByteInputStreamFlatDefaultCharsetYieldsUtf8Bytes() {
        withRuntimeTestRegisteredFlatString("A\u{00E9}") { data, length, byteCount, hash in
            let streamRaw = __kk_string_byteInputStream_flat(data, length, byteCount, hash)
            #expect(readInputStreamBytes(streamRaw) == [65, 195, 169])
        }
    }

    @Test func testByteArrayInputStreamRangeValid() {
        let array = makeByteArray([10, 20, 30, 40, 50])
        var thrown = 0
        let streamRaw = __kk_bytearray_inputStream_range(array, 1, 3, &thrown)
        #expect(thrown == 0)
        #expect(readInputStreamBytes(streamRaw) == [20, 30, 40])
    }

    @Test func testByteArrayInputStreamZeroLengthReadAtEof() {
        var thrown = 0
        let whole = __kk_bytearray_inputStream(makeByteArray([7]), &thrown)
        #expect(thrown == 0)
        let range = __kk_bytearray_inputStream_range(makeByteArray([0, 7, 0]), 1, 1, &thrown)
        #expect(thrown == 0)
        let stringStream = withRuntimeTestRegisteredFlatString("A") { data, length, byteCount, hash in
            __kk_string_byteInputStream_flat(data, length, byteCount, hash)
        }
        let empty = __kk_bytearrayinputstream_new(makeByteArray([]), &thrown)
        #expect(thrown == 0)
        for (stream, expectedByte) in [(whole, 7), (range, 7), (stringStream, 65), (empty, -1)] {
            let buffer = makeByteArray([99])
            let emptyBuffer = makeByteArray([])
            let initial = expectedByte == -1 ? -1 : 0
            let count = expectedByte == -1 ? 0 : 1
            #expect(__kk_input_stream_read_range(stream, buffer, 1, 0, &thrown) == initial)
            #expect(thrown == 0)
            #expect(__kk_input_stream_read_bytes(stream, emptyBuffer, &thrown) == initial)
            #expect(thrown == 0)
            #expect(__kk_input_stream_available_throwing(stream, &thrown) == count)
            #expect(thrown == 0)
            #expect(__kk_input_stream_read(stream, &thrown) == expectedByte)
            #expect(thrown == 0)
            #expect(__kk_input_stream_read_range(stream, buffer, 1, 0, &thrown) == -1)
            #expect(thrown == 0)
            #expect(__kk_input_stream_read_bytes(stream, emptyBuffer, &thrown) == -1)
            #expect(thrown == 0)
            #expect(runtimeArrayBox(from: buffer)?[0] == 99)
            #expect(__kk_input_stream_read_range(stream, buffer, 2, 0, &thrown) == -1)
            #expect(thrown != 0)
            thrown = 0
            _ = __kk_input_stream_close_throwing(stream, &thrown)
            #expect(thrown == 0)
            #expect(__kk_input_stream_read_bytes(stream, emptyBuffer, &thrown) == -1)
            #expect(thrown == 0)
            _ = __kk_input_stream_reset(stream, &thrown)
            #expect(thrown == 0)
            #expect(__kk_input_stream_read_bytes(stream, emptyBuffer, &thrown) == initial)
            #expect(thrown == 0)
            #expect(__kk_input_stream_available_throwing(stream, &thrown) == count)
            #expect(thrown == 0)
        }

        // An ordinary native InputStream still returns zero for an empty read.
        let generic = registerRuntimeObject(RuntimeInputStreamBox(data: Data()))
        #expect(__kk_input_stream_read_bytes(generic, makeByteArray([]), &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func testByteArrayInputStreamRangeOverflowDoesNotTrap() {
        let array = makeByteArray([1, 2, 3])
        var thrown = 0

        // Int.max offset
        _ = __kk_bytearray_inputStream_range(array, Int.max, 1, &thrown)
        #expect(thrown != 0)

        // Int.max length
        thrown = 0
        _ = __kk_bytearray_inputStream_range(array, 0, Int.max, &thrown)
        #expect(thrown != 0)

        // offset + length would overflow
        thrown = 0
        _ = __kk_bytearray_inputStream_range(array, Int.max - 1, 2, &thrown)
        #expect(thrown != 0)

        // Int.min offset or length
        thrown = 0
        _ = __kk_bytearray_inputStream_range(array, Int.min, 1, &thrown)
        #expect(thrown != 0)

        thrown = 0
        _ = __kk_bytearray_inputStream_range(array, 0, Int.min, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func fileSystemExceptionMessagesPreserveLogicalUTF16() {
        let scenarios: [(file: [UInt16], other: [UInt16], reason: [UInt16])] = [
            (Array("file".utf16), Array("other".utf16), Array("reason".utf16)),
            ([0x61, 0xE800], Array("other".utf16), [0xE800, 0xE000]),
            ([0xE800, 0xE000, 0x62], [0x6F, 0xE800, 0xE800, 0xE7FF], [0xD800, 0x41, 0xDC00, 0xE800]),
            ([0x65, 0x0301, 0xD83D, 0xDE00], [0x6F, 0xE000], [0xD83D, 0xDE00, 0xE7FF]),
            ([0xE7FF, 0xE000], [0xE800, 0xE7FF], []),
        ]
        let constructors: [((Int) -> Int, (Int, Int) -> Int, (Int, Int, Int) -> Int)] = [
            (__kk_file_system_exception_new_file, __kk_file_system_exception_new_file_other,
             __kk_file_system_exception_new_file_other_reason),
            (__kk_file_already_exists_exception_new_file, __kk_file_already_exists_exception_new_file_other,
             __kk_file_already_exists_exception_new_file_other_reason),
            (__kk_access_denied_exception_new_file, __kk_access_denied_exception_new_file_other,
             __kk_access_denied_exception_new_file_other_reason),
            (__kk_no_such_file_exception_new_file, __kk_no_such_file_exception_new_file_other,
             __kk_no_such_file_exception_new_file_other_reason),
        ]
        for scenario in scenarios {
            let file = runtimeTestFileHandle(String(decoding: scenario.file, as: UTF16.self))
            let otherFile = runtimeTestFileHandle(String(decoding: scenario.other, as: UTF16.self))
            let reason = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits(scenario.reason))
            let emptyReason = runtimeMakeStringRaw("")
            for (one, two, three) in constructors {
                let variants: [(raw: Int, other: Int?, reason: Int?, units: [UInt16]?)] = [
                    (one(file), nil, nil, nil),
                    (two(file, otherFile), otherFile, nil, nil),
                    (three(file, otherFile, reason), otherFile, reason, scenario.reason),
                    (three(file, runtimeNullSentinelInt, reason), nil, reason, scenario.reason),
                    (three(file, otherFile, runtimeNullSentinelInt), otherFile, nil, nil),
                    (three(file, runtimeNullSentinelInt, emptyReason), nil, emptyReason, []),
                ]
                for variant in variants {
                    var expected = scenario.file
                    if variant.other != nil {
                        expected.append(contentsOf: " -> ".utf16)
                        expected.append(contentsOf: scenario.other)
                    }
                    if let units = variant.units {
                        expected.append(contentsOf: ": ".utf16)
                        expected.append(contentsOf: units)
                    }
                    #expect(runtimeStringUTF16CodeUnits(__kk_throwable_message(variant.raw)) == expected)
                    #expect(__kk_file_system_exception_file(variant.raw) == file)
                    #expect(__kk_file_system_exception_other(variant.raw) == (variant.other ?? runtimeNullSentinelInt))
                    #expect(__kk_file_system_exception_reason(variant.raw) == (variant.reason ?? runtimeNullSentinelInt))
                }
            }
        }

        // Native allocations receive host text rather than encoded Kotlin handles.
        let fileHost = "\u{E800}\u{E000}"
        let otherHost = "\u{E800}\u{E7FF}"
        let reasonHost = "\u{E800}\u{E800}😀"
        let native = runtimeAllocateFileSystemException(file: fileHost, other: otherHost, reason: reasonHost)
        #expect(runtimeStringUTF16CodeUnits(__kk_throwable_message(native))
            == Array("\(fileHost) -> \(otherHost): \(reasonHost)".utf16))
        #expect(runtimeStringUTF16CodeUnits(__kk_file_system_exception_reason(native)) == Array(reasonHost.utf16))
    }

    private func makeTempFile(contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func runtimeTestFileHandle(_ path: String) -> Int {
        __kk_file_new(runtimeStringRaw(path))
    }

    private func runtimeStringRaw(_ value: String) -> Int {
        let bytes = Array(value.utf8)
        return bytes.withUnsafeBufferPointer { buffer -> Int in
            let baseAddress = buffer.baseAddress ?? UnsafePointer<UInt8>(bitPattern: 0x1)!
            return Int(bitPattern: kk_string_from_utf8(baseAddress, Int32(bytes.count)))
        }
    }

    private func readInputStreamBytes(_ streamRaw: Int) -> [Int] {
        var result: [Int] = []
        var thrown = 0
        while true {
            let byte = __kk_input_stream_read(streamRaw, &thrown)
            #expect(thrown == 0)
            if byte < 0 {
                return result
            }
            result.append(byte)
        }
    }

    private func readString(_ raw: Int) -> String? {
        extractString(from: UnsafeMutableRawPointer(bitPattern: raw))
    }
}

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeIoFileFamilyContractTests {
    @Test
    func listDistinguishesMissingFromNonDirectoryTraversal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("file")
        try Data([1]).write(to: file)
        var thrown = 0
        _ = __kk_io_fs_list(runtimeMakeStringRaw(file.path + "/child"), &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.IOException")
        _ = __kk_io_fs_list(runtimeMakeStringRaw(root.appendingPathComponent("absent").path), &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlinx.io.files.FileNotFoundException")
        _ = __kk_io_fs_list(runtimeMakeStringRaw(root.path), &thrown)
        #expect(thrown == 0)
    }

    @Test
    func temporaryDirectoryBridgeUsesMatchingHostActual() {
        #if canImport(Darwin)
        let expected = NSTemporaryDirectory()
        #else
        let path = getenv("TMPDIR") ?? getenv("TMP")
        let expected = path.map { String(cString: $0) } ?? ""
        #endif
        let raw = __kk_io_fs_temporary_directory()
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) == expected)
        // Fresh-process environment variants are a separate finite CLI gate.
        // This test does not mutate process-wide environment during parallel tests.
    }
}

private func resetRuntimeResourceAccessTestState() {
    unsetenv("KSWIFTK_RESOURCE_ROOT")
}

@Suite(.runtimeIsolation(.gcOnly, resetAdditionalState: resetRuntimeResourceAccessTestState))
struct RuntimeResourceAccessTests {
    @Test func resourceExistsAndReadAsText() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
        }

        let fileURL = dir.appendingPathComponent("hello.txt")
        try "hello resource".write(to: fileURL, atomically: true, encoding: .utf8)
        setenv("KSWIFTK_RESOURCE_ROOT", dir.path, 1)

        #expect(__kk_resource_exists(runtimeString("hello.txt")) != 0)

        var thrown = 0
        let textRaw = __kk_readResourceAsText(runtimeString("hello.txt"), &thrown)
        #expect(thrown == 0)
        #expect(stringValue(textRaw) == "hello resource")
    }

    @Test func classLoaderReturnsStreamAndPath() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
        }

        let fileURL = dir.appendingPathComponent("bytes.bin")
        try Data([65, 66]).write(to: fileURL)
        setenv("KSWIFTK_RESOURCE_ROOT", dir.path, 1)

        let loaderRaw = __kk_classloader_getSystemClassLoader()
        let pathRaw = __kk_classloader_getResource(loaderRaw, runtimeString("bytes.bin"))
        #expect(stringValue(pathRaw) == fileURL.path)

        let streamRaw = __kk_classloader_getResourceAsStream(loaderRaw, runtimeString("bytes.bin"))
        var thrown: Int = 0
        #expect(__kk_input_stream_read(streamRaw, &thrown) == 65)
        #expect(__kk_input_stream_read(streamRaw, &thrown) == 66)
        #expect(__kk_input_stream_read(streamRaw, &thrown) == -1)
        #expect(__kk_input_stream_close_throwing(streamRaw, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func resourceAccessRejectsSymlinksAndParentTraversal() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = base.appendingPathComponent("resources", isDirectory: true)
        let outside = base.appendingPathComponent("secret.txt")
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try "outside secret".write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("file-link.txt"),
            withDestinationURL: outside
        )
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("directory-link", isDirectory: true),
            withDestinationURL: base
        )
        setenv("KSWIFTK_RESOURCE_ROOT", root.path, 1)
        defer { try? FileManager.default.removeItem(at: base) }

        #expect(kk_unbox_bool(__kk_resource_exists(runtimeString("file-link.txt"))) == 0)
        #expect(kk_unbox_bool(__kk_resource_exists(runtimeString("directory-link/secret.txt"))) == 0)
        #expect(kk_unbox_bool(__kk_resource_exists(runtimeString("../secret.txt"))) == 0)

        let loaderRaw = __kk_classloader_getSystemClassLoader()
        #expect(__kk_classloader_getResource(loaderRaw, runtimeString("file-link.txt")) == runtimeNullSentinelInt)
        #expect(__kk_classloader_getResourceAsStream(loaderRaw, runtimeString("directory-link/secret.txt")) == runtimeNullSentinelInt)

        var thrown = 0
        let textRaw = __kk_readResourceAsText(runtimeString("file-link.txt"), &thrown)
        #expect(thrown != 0)
        #expect(stringValue(textRaw).isEmpty)
    }

    @Test func nestedRegularResourceRemainsReadable() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = dir.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try "nested resource".write(
            to: nested.appendingPathComponent("hello.txt"),
            atomically: true,
            encoding: .utf8
        )
        setenv("KSWIFTK_RESOURCE_ROOT", dir.path, 1)

        var thrown = 0
        let textRaw = __kk_readResourceAsText(runtimeString("nested/hello.txt"), &thrown)
        #expect(thrown == 0)
        #expect(stringValue(textRaw) == "nested resource")
    }
}
