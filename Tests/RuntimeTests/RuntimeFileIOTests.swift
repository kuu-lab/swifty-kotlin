import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeFileIOTests {
    @Test func testReadTextReturnsUtf8Contents() throws {
        let fileURL = try makeTempFile(contents: "alpha\nbeta")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let fileRaw = runtimeTestFileHandle(fileURL.path)
        var thrown = 0
        let textRaw = __kk_file_readText(fileRaw, __kk_charset_utf_8(), &thrown)

        #expect(thrown == 0)
        #expect(readString(textRaw) == "alpha\nbeta")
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
