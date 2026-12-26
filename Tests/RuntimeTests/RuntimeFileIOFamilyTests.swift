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
        withFlatString("A\u{00E9}") { data, length, byteCount, hash in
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
        let stringStream = withFlatString("A") { data, length, byteCount, hash in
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

    private func withFlatString<T>(
        _ value: String,
        _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> T
    ) -> T {
        var length = 0
        var byteCount = 0
        var hash = 0
        let data = runtimeRegisterFlatString(
            value,
            outLength: &length,
            outByteCount: &byteCount,
            outHash: &hash
        )
        return body(data.map { UnsafePointer($0) }, length, byteCount, hash)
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

import Foundation
@testable import Runtime
import Testing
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
