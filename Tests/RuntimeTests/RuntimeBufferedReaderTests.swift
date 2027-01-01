#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

// MARK: - STDLIB-IO-FN-040 lambda thunks for useLines
//
// Block receives the remaining lines as a boxed Int — a `RuntimeSequenceBox`
// raw pointer whose pull-source drains the reader lazily. We materialise it
// through the sequence source path, read its size, and box the count back as
// an Int — matching the collection HOF lambda ABI consumed by
// `runtimeInvokeCollectionLambda1`.

// MARK: - STDLIB-IO-FN-017 lambda thunks for forEachLine
//
// Action receives each line as a raw String pointer (boxed Int). We extract the
// Swift String value and accumulate it into `forEachLineCollectedLines` so tests
// can assert which lines were visited.

nonisolated(unsafe) private var forEachLineCollectedLines: [String] = []

private let forEachLineCollector: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, lineRaw, outThrown in
    outThrown?.pointee = 0
    if let str = extractString(from: UnsafeMutableRawPointer(bitPattern: lineRaw)) {
        forEachLineCollectedLines.append(str)
    }
    return 0
}

private let forEachLineAlwaysThrows: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "ActionError: forEachLine action threw")
    return 0
}

private let useLinesCountsLines: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, outThrown in
    outThrown?.pointee = 0
    guard let elements = runtimeSequenceSourceElements(from: value) else {
        return kk_box_int(-1)
    }
    return kk_box_int(elements.count)
}

private let useLinesAlwaysThrows: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "BlockError: useLines lambda threw")
    return 0
}

private func fnPtrInt(_ fn: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int) -> Int {
    Int(bitPattern: unsafeBitCast(fn, to: UnsafeRawPointer.self))
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeBufferedReaderTests {
    @Test func testReaderConstructorAcceptsSequenceInputStream() {
        let first = RuntimeInputStreamBox(data: Data("a".utf8))
        let second = RuntimeInputStreamBox(data: Data("b\n日本語\n".utf8))
        let stream = RuntimeSequenceInputStreamBox(
            first: registerRuntimeObject(first),
            second: registerRuntimeObject(second)
        )
        let readerRaw = __kk_buffered_reader_new(__kk_input_stream_reader_new(registerRuntimeObject(stream)))
        #expect(first.available() == 1)
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "ab")
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "日本語")
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
        _ = __kk_buffered_reader_close(readerRaw)
        #expect(first.readByte() == -1)
        #expect(second.readByte() == -1)
    }

    @Test func testSequenceInputAvailabilityAfterSwitchingToSecondStream() {
        let stream = RuntimeSequenceInputStreamBox(
            first: registerRuntimeObject(RuntimeInputStreamBox(data: Data("a".utf8))),
            second: registerRuntimeObject(RuntimeInputStreamBox(data: Data("bc".utf8)))
        )
        #expect(stream.readByte() == 97)
        #expect(stream.readByte() == 98)
        #expect(stream.available() == 1)
        stream.close()
    }

    @Test func testReaderConstructorsPreserveCursorAndCloseUnderlyingStream() {
        let stream = RuntimeInputStreamBox(data: Data("!hello\n日本語\rα\r\nlast".utf8))
        let streamRaw = registerRuntimeObject(stream)
        let decoderRaw = __kk_input_stream_reader_new(streamRaw)
        #expect(stream.readByte() == 33)
        let readerRaw = __kk_buffered_reader_new(decoderRaw)
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "hello")
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "日本語")
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "α")
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "last")
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
        _ = __kk_buffered_reader_close(readerRaw)
        _ = __kk_buffered_reader_close(readerRaw)
        #expect(__kk_buffered_reader_read(decoderRaw) == -1)
        #expect(kk_unbox_bool(__kk_buffered_reader_ready(decoderRaw)) == 0)
    }

    @Test func testReaderConstructorCloseBeforeReadingClosesStream() {
        let stream = RuntimeInputStreamBox(data: Data("unread".utf8))
        let decoderRaw = __kk_input_stream_reader_new(registerRuntimeObject(stream))
        let readerRaw = __kk_buffered_reader_new(decoderRaw)
        _ = __kk_buffered_reader_close(readerRaw)
        #expect(stream.readByte() == -1)
        #expect(stream.available() == 0)
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
    }

    @Test func testReaderConstructorsRetainUTF8AndCRLFAcrossRefills() {
        let line = String(repeating: "a", count: 4095)
        let content = line + "\r\n" + String(repeating: "b", count: 4093) + "日本語\n"
        let streamRaw = registerRuntimeObject(RuntimeInputStreamBox(data: Data(content.utf8)))
        let readerRaw = __kk_buffered_reader_new(__kk_input_stream_reader_new(streamRaw))
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == line)
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == String(repeating: "b", count: 4093) + "日本語")
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
        _ = __kk_buffered_reader_close(readerRaw)
    }

    @Test func testLineTerminatorsAcrossConsumedPrefixAndRefill() throws {
        let content = "a\nb\r\n\r日本語\r"
        let expected = ["a", "b", "", "日本語"]
        let file = try runtimeTestWriteTemporaryUTF8File(contents: content)
        defer { try? FileManager.default.removeItem(at: file) }
        let buffered = RuntimeBufferedReaderBox(inputStream: RuntimeInputStreamBox(data: try Data(contentsOf: file)), chunkSize: 4)
        let inMemory = RuntimeBufferedReaderBox(data: Data(content.utf8))
        for reader in [buffered, inMemory] {
            for line in expected { #expect(reader.readLine() == line) }
            #expect(reader.readLine() == nil)
            #expect(reader.readLine() == nil)
            reader.close()
            #expect(reader.readLine() == nil)
        }
    }

    @Test func testBufferedReaderHandlesMixedLineEndingsAndNoTrailingEmptyLine() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "alpha\r\nbeta\rgamma\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)

        #expect(thrown == 0)
        #expect(readerRaw != 0)
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "alpha")
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "beta")
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "gamma")
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
    }

    @Test func testBufferedReaderEmptyFileIsImmediateEOF() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)

        #expect(thrown == 0)
        #expect(readerRaw != 0)
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
        let linesRaw = __kk_buffered_reader_readLines(readerRaw)
        #expect(runtimeListBox(from: linesRaw)?.elements.count == 0)
    }

    // MARK: - STDLIB-IO-FN-022: BufferedReader.iterator()

    @Test func testBufferedReaderIteratorYieldsLinesInOrder() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "alpha\nbeta\ngamma\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)
        #expect(readerRaw != 0)

        let iterRaw = __kk_buffered_reader_iterator(readerRaw)
        #expect(iterRaw != 0)
        #expect(runtimeBufferedLineIteratorBox(from: iterRaw) != nil)

        #expect(kk_iterator_hasNext(iterRaw, nil) == 1)
        #expect(readString(kk_iterator_next(iterRaw, nil)) == "alpha")
        #expect(kk_iterator_hasNext(iterRaw, nil) == 1)
        #expect(readString(kk_iterator_next(iterRaw, nil)) == "beta")
        #expect(kk_iterator_hasNext(iterRaw, nil) == 1)
        #expect(readString(kk_iterator_next(iterRaw, nil)) == "gamma")
        #expect(kk_iterator_hasNext(iterRaw, nil) == 0)
    }

    @Test func testBufferedReaderIteratorOnEmptyFileYieldsNoElements() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        let iterRaw = __kk_buffered_reader_iterator(readerRaw)
        #expect(iterRaw != 0)
        #expect(kk_iterator_hasNext(iterRaw, nil) == 0)
    }

    // MARK: - STDLIB-IO-FN-033: Reader.readText()

    @Test func testReaderReadTextReturnsRemainingContentsAsSingleString() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "alpha\nbeta\ngamma")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)
        #expect(readerRaw != 0)

        let textRaw = __kk_reader_readText(readerRaw, &thrown)
        #expect(thrown == 0)
        #expect(readString(textRaw) == "alpha\nbeta\ngamma")
    }

    @Test func testReaderReadTextAfterPartialReadReturnsOnlyTheRemainder() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "alpha\nbeta\ngamma")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "alpha")
        let textRaw = __kk_reader_readText(readerRaw, &thrown)
        #expect(thrown == 0)
        #expect(readString(textRaw) == "beta\ngamma")
    }

    @Test func testReaderReadTextOnEmptyFileReturnsEmptyString() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        let textRaw = __kk_reader_readText(readerRaw, &thrown)
        #expect(thrown == 0)
        #expect(readString(textRaw) == "")
    }

    @Test func testReaderReadTextAfterCloseThrowsIOException() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "alpha\nbeta")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)
        #expect(__kk_buffered_reader_close(readerRaw) == 0)

        let textRaw = __kk_reader_readText(readerRaw, &thrown)
        #expect(textRaw == 0)
        #expect(runtimeThrowableBox(from: thrown) != nil)
    }

    @Test func testReaderReadTextHandlesMultilineUTF8Content() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "α😀\nβ\nγ")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        let textRaw = __kk_reader_readText(readerRaw, &thrown)
        #expect(thrown == 0)
        #expect(readString(textRaw) == "α😀\nβ\nγ")
    }

    @Test func testBufferedReaderIteratorAfterCloseYieldsNoElements() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "first\nsecond\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)
        #expect(__kk_buffered_reader_close(readerRaw) == 0)

        let iterRaw = __kk_buffered_reader_iterator(readerRaw)
        #expect(iterRaw != 0)
        #expect(kk_iterator_hasNext(iterRaw, nil) == 0)
    }

    @Test func testBufferedReaderCloseStopsReading() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "first\nsecond")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)

        #expect(thrown == 0)
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "first")
        #expect(__kk_buffered_reader_close(readerRaw) == 0)
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
        let linesRaw = __kk_buffered_reader_readLines(readerRaw)
        #expect(runtimeListBox(from: linesRaw)?.elements.count == 0)
    }

    @Test func testBufferedReaderOpenFailureReturnsNoReaderObject() {
        let missingPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        let baselineObjectCount = kk_runtime_heap_object_count()

        var thrown = 0
        let readerRaw = openBufferedReader(missingPath, outThrown: &thrown)

        #expect(thrown != 0)
        #expect(readerRaw == 0)
        #expect(kk_runtime_heap_object_count() == baselineObjectCount)
    }

    @Test func testPathBufferedReaderHandlesSmallBufferReads() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "path-alpha\npath-beta")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, bufferSize: 2, outThrown: &thrown)

        #expect(thrown == 0)
        #expect(readerRaw != 0)
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "path-alpha")
        #expect(readString(__kk_buffered_reader_readLine(readerRaw)) == "path-beta")
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
    }

    @Test func testPathBufferedReaderOpenFailureReturnsNoReaderObject() {
        let missingPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        let baselineObjectCount = kk_runtime_heap_object_count()

        var thrown = 0
        let readerRaw = openBufferedReader(missingPath, bufferSize: 4096, outThrown: &thrown)

        #expect(thrown != 0)
        #expect(readerRaw == 0)
        #expect(kk_runtime_heap_object_count() == baselineObjectCount)
    }

    // MARK: - STDLIB-IO-FN-040: BufferedReader.useLines

    @Test func testBufferedReaderUseLinesInvokesBlockWithMaterialisedLines() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "alpha\nbeta\ngamma\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)
        #expect(readerRaw != 0)

        let result = __kk_buffered_reader_useLines(readerRaw, fnPtrInt(useLinesCountsLines), 0, &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_int(result) == 3)
    }

    @Test func testBufferedReaderUseLinesEmptyFileReturnsZeroLines() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        let result = __kk_buffered_reader_useLines(readerRaw, fnPtrInt(useLinesCountsLines), 0, &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_int(result) == 0)
    }

    @Test func testBufferedReaderUseLinesPropagatesThrownFromBlock() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "one\ntwo\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        let result = __kk_buffered_reader_useLines(readerRaw, fnPtrInt(useLinesAlwaysThrows), 0, &thrown)
        #expect(result == 0)
        #expect(thrown != 0, "block exception should surface via outThrown")
    }

    @Test func testBufferedReaderUseLinesClosesReaderAfterBlock() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "first\nsecond\nthird\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        _ = __kk_buffered_reader_useLines(readerRaw, fnPtrInt(useLinesCountsLines), 0, &thrown)
        #expect(thrown == 0)

        // After useLines returns, the reader is closed and yields no further lines
        // (mirrors the JVM `use { }` contract on the underlying Reader).
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt)
    }

    // MARK: - STDLIB-IO-FN-017: BufferedReader.forEachLine

    @Test func testBufferedReaderForEachLineInvokesActionForEachLine() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "alpha\nbeta\ngamma\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        forEachLineCollectedLines = []
        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)
        #expect(readerRaw != 0)

        _ = __kk_buffered_reader_forEachLine(readerRaw, fnPtrInt(forEachLineCollector), 0, &thrown)
        #expect(thrown == 0)
        #expect(forEachLineCollectedLines == ["alpha", "beta", "gamma"])
    }

    @Test func testBufferedReaderForEachLineEmptyFileInvokesNoAction() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        forEachLineCollectedLines = []
        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        _ = __kk_buffered_reader_forEachLine(readerRaw, fnPtrInt(forEachLineCollector), 0, &thrown)
        #expect(thrown == 0)
        #expect(forEachLineCollectedLines == [], "action should not be called for an empty file")
    }

    @Test func testBufferedReaderForEachLinePropagatesThrownFromAction() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "one\ntwo\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        let result = __kk_buffered_reader_forEachLine(readerRaw, fnPtrInt(forEachLineAlwaysThrows), 0, &thrown)
        #expect(result == 0)
        #expect(thrown != 0, "action exception should surface via outThrown")
    }

    @Test func testBufferedReaderForEachLineDoesNotCloseReaderAfterIteration() throws {
        let fileURL = try runtimeTestWriteTemporaryUTF8File(contents: "first\nsecond\n")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        var thrown = 0
        let readerRaw = openBufferedReader(fileURL.path, outThrown: &thrown)
        #expect(thrown == 0)

        forEachLineCollectedLines = []
        _ = __kk_buffered_reader_forEachLine(readerRaw, fnPtrInt(forEachLineCollector), 0, &thrown)
        #expect(thrown == 0)
        #expect(forEachLineCollectedLines == ["first", "second"])

        // After forEachLine returns, the reader is still open. All lines have been
        // consumed, so the next readLine returns null sentinel — but the reader handle
        // itself is still valid (not released). This differs from useLines.
        #expect(__kk_buffered_reader_readLine(readerRaw) == runtimeNullSentinelInt,
                "all lines already consumed; reader still open but at EOF")
    }

    @Test func testReaderClosedLinesAndPartialUTF8Lead() throws {
        let data = Data([0x41, 0xC3, 0xA9, 0xE2, 0x82])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try data.write(to: file)
        for reader in [RuntimeBufferedReaderBox(inputStream: RuntimeInputStreamBox(data: try Data(contentsOf: file)), chunkSize: 2), RuntimeBufferedReaderBox(data: data)] {
            #expect((0 ..< 6).map { _ in reader.read() } == [0x41, 0xE9, 0xE2, 0x82, -1, -1])
            reader.close()
            #expect(reader.readLines().isEmpty)
        }
    }

    /// Fixture replacement for the removed `kk_path_bufferedReader` (CLEANUP-STUB-115).
    /// Load the file, then use the production input-stream reader path.
    private func openBufferedReader(_ path: String, bufferSize: Int = 8192, outThrown: inout Int) -> Int {
        outThrown = 0
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            return registerRuntimeObject(RuntimeBufferedReaderBox(inputStream: RuntimeInputStreamBox(data: data), chunkSize: bufferSize))
        } catch {
            outThrown = runtimeAllocateThrowable(message: "IOException: \(error.localizedDescription)")
            return 0
        }
    }

    private func readString(_ raw: Int) -> String? {
        extractString(from: UnsafeMutableRawPointer(bitPattern: raw))
    }
}
#endif
