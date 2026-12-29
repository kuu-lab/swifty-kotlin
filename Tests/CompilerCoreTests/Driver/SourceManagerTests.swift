#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct SourceManagerTests {
    @Test
    func jvmDeclarationProvenanceFollowsFileIdentityAndSnapshot() {
        let manager = SourceManager()
        let contracts: [(JVMSourceProvenance, Bool, Bool)] = [
            (.importedClassfile, true, true), (.importedProjection, true, true),
            (.pluginGenerated, true, true), (.jdkPlatform, false, true),
            (.jdkStreamPlatform, false, false),
        ]
        for (offset, contract) in contracts.enumerated() {
            let path = "RenamedContract\(offset).kt"
            let id = manager.addFile(path: path, contents: Data("contract".utf8),
                                     origin: .residualStdlib, jvmProvenance: contract.0)
            let snapshot = manager.makeSnapshotCopy()
            #expect(manager.addGeneratedJVMDeclaration(path: path, contents: Data("contract".utf8),
                                                       provenance: contract.0) == id)
            #expect(manager.addGeneratedJVMDeclaration(path: path, contents: Data("different".utf8),
                                                       provenance: contract.0) == nil)
            #expect(manager.origin(of: id) == .residualStdlib)
            #expect(manager.jvmProvenance(of: id)?.usesImportedDeclarationRules == contract.1)
            #expect(manager.jvmProvenance(of: id)?.exposesStaticCompanionImports == contract.2)
            #expect(manager.addFile(path: path, contents: Data("contract".utf8)) == id)
            #expect(manager.jvmProvenance(of: id) == contract.0)
            #expect(manager.addFile(path: path, contents: Data("replacement".utf8)) == id)
            #expect(manager.jvmProvenance(of: id) == nil)
            #expect(manager.addGeneratedJVMDeclaration(path: path, contents: Data("replacement".utf8),
                                                       provenance: contract.0) == nil)
            #expect(manager.addGeneratedJVMDeclaration(path: path, contents: Data("different".utf8),
                                                       provenance: contract.0) == nil)
            #expect(manager.contents(of: id) == Data("replacement".utf8))
            #expect(snapshot.jvmProvenance(of: id) == contract.0)
        }
        let lookalike = manager.addFile(path: "<kswiftk-jvm-import>/user.kt", contents: Data())
        let residual = manager.addFile(path: "<kswiftk-jvm>/platform/lookalike.kt", contents: Data(),
                                        origin: .residualStdlib)
        #expect(manager.jvmProvenance(of: lookalike) == nil)
        #expect(manager.jvmProvenance(of: residual) == nil)
        #expect(manager.jvmProvenance(of: FileID(rawValue: 1_000)) == nil)
    }

    @Test
    func testAddFileAndLookupByIDAndEnumeration() {
        let manager = SourceManager()
        let id = manager.addFile(path: "in-memory.kt", contents: Data("line1\nline2".utf8))

        #expect(manager.path(of: id) == "in-memory.kt")
        #expect(String(decoding: manager.contents(of: id), as: UTF8.self) == "line1\nline2")
        #expect(manager.fileCount == 1)
        #expect(manager.fileIDs() == [id])
    }

    @Test
    func testAddFileByPathLoadsContents() throws {
        let manager = SourceManager()

        try withTemporaryFile(contents: "abc") { path in
            let id = try manager.addFile(path: path)
            #expect(manager.path(of: id) == path)
            #expect(String(decoding: manager.contents(of: id), as: UTF8.self) == "abc")
        }
    }

    @Test
    func testAddFileWithSamePathAndSameContentsReusesExistingRecord() {
        let manager = SourceManager()
        let original = Data("line1\nline2".utf8)
        let id0 = manager.addFile(path: "dup.kt", contents: original)
        let id1 = manager.addFile(path: "dup.kt", contents: original)

        #expect(id0 == id1)
        #expect(manager.fileCount == 1)
        #expect(
            String(bytes: manager.contents(of: id0), encoding: .utf8) ==
            "line1\nline2"
        )
    }

    @Test
    func testAddFileWithSamePathAndDifferentContentsUpdatesRecordInPlace() {
        let manager = SourceManager()
        let id = manager.addFile(path: "dup.kt", contents: Data("old\ntext".utf8))
        let reusedID = manager.addFile(path: "dup.kt", contents: Data("new\ncontent\n".utf8))

        #expect(id == reusedID)
        #expect(manager.fileCount == 1)
        #expect(
            String(bytes: manager.contents(of: id), encoding: .utf8) ==
            "new\ncontent\n"
        )
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 12)) ==
            LineColumn(line: 3, column: 1)
        )
    }

    @Test
    func testSameContentPreservesOriginAndSnapshotWhileChangedContentReindexesUTF16() {
        let manager = SourceManager()
        let original = Data("A😀\nZ".utf8)
        let updated = Data("head\nB𐐷Y\n".utf8)
        let id = manager.addFile(path: "mixed.kt", contents: original, origin: .bundledStdlib)
        let other = manager.addFile(path: "other.kt", contents: Data("other".utf8))
        let snapshot = manager.makeSnapshotCopy()

        #expect(manager.addFile(path: "mixed.kt", contents: original, origin: .user) == id)
        #expect(manager.origin(of: id) == .bundledStdlib)
        #expect(manager.addFile(path: "mixed.kt", contents: updated, origin: .residualStdlib) == id)
        #expect(manager.addFile(path: "mixed.kt", contents: updated, origin: .user) == id)
        #expect(manager.origin(of: id) == .residualStdlib)
        #expect(manager.fileIDs() == [id, other])
        #expect(manager.fileID(forPath: "mixed.kt") == id)
        #expect(manager.contents(of: other) == Data("other".utf8))
        #expect(manager.contents(of: id) == updated)

        let originalEnd = SourceLocation(file: id, offset: 5)
        #expect(snapshot.contents(of: id) == original)
        #expect(snapshot.origin(of: id) == .bundledStdlib)
        #expect(snapshot.lspPosition(of: originalEnd).line == 0)
        #expect(snapshot.lspPosition(of: originalEnd).character == 3)
        let updatedEnd = SourceLocation(file: id, offset: 10)
        #expect(manager.lspPosition(of: updatedEnd).line == 1)
        #expect(manager.lspPosition(of: updatedEnd).character == 3)
        #expect(manager.lineColumn(of: updatedEnd) == LineColumn(line: 2, column: 3))
        #expect(snapshot.fileIDs() == [id, other])
        #expect(snapshot.fileID(forPath: "mixed.kt") == id)
        #expect(manager.addFile(path: "third.kt", contents: Data()).rawValue == other.rawValue + 1)
        #expect(snapshot.fileCount == 2)
    }

    @Test
    func testInvalidFileIDUsesSafeFallbacks() {
        let manager = SourceManager()
        let invalid = FileID(rawValue: 999)

        #expect(manager.contents(of: invalid) == Data())
        #expect(manager.path(of: invalid) == "")

        let loc = SourceLocation(file: invalid, offset: 10)
        #expect(manager.lineColumn(of: loc) == LineColumn(line: 1, column: 1))

        let slice = manager.slice(makeRange(file: invalid, start: 0, end: 10))
        #expect(String(slice) == "")
    }

    @Test
    func testLineColumnClampsOffsetsAndHandlesUnicode() {
        let manager = SourceManager()
        let id = manager.addFile(path: "unicode.kt", contents: Data("a\néx\n".utf8))

        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: -10)) ==
            LineColumn(line: 1, column: 1)
        )
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 1)) ==
            LineColumn(line: 1, column: 2)
        )
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 2)) ==
            LineColumn(line: 2, column: 1)
        )
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 5)) ==
            LineColumn(line: 2, column: 3)
        )
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 6)) ==
            LineColumn(line: 3, column: 1)
        )
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 100)) ==
            LineColumn(line: 3, column: 1)
        )
    }

    @Test
    func testLSPByteOffsetsRetainOriginalMalformedUTF8Coordinates() {
        let manager = SourceManager()
        let payload: [UInt8] = [0xFF, 0xF0, 0x9F, 0x98, 0x80, 0x61, 0x0D, 0x0A, 0xE2, 0x82]
        let padded = Data([0x78] + payload + [0x79])
        for (index, data) in [Data(payload), padded[1 ..< padded.count - 1]].enumerated() {
            #expect(data.startIndex == index)
            let id = manager.addFile(path: "malformed\(index).kt", contents: data)
            // Replacement of one byte, both UTF-16 halves of an emoji, ASCII, then CRLF.
            for (character, offset) in [(Int.min, 0), (0, 0), (1, 1), (2, 5), (3, 5), (4, 6), (Int.max, 6)] {
                #expect(manager.offset(ofLine: 0, utf16Character: character, in: id) == offset)
            }
            // One replacement for the truncated two-byte maximal subpart at EOF.
            #expect(manager.offset(ofLine: 1, utf16Character: 0, in: id) == 8)
            #expect(manager.offset(ofLine: 1, utf16Character: 1, in: id) == 10)
            #expect(manager.offset(ofLine: 1, utf16Character: Int.max, in: id) == 10)
            #expect(manager.offset(ofLine: Int.max, utf16Character: 1, in: id) == 10)
            #expect(manager.lspPosition(of: SourceLocation(file: id, offset: 1)).character == 1)
            #expect(manager.lspPosition(of: SourceLocation(file: id, offset: 6)).character == 4)
            #expect(manager.lspPosition(of: SourceLocation(file: id, offset: 10)).character == 1)
        }
        let singleByte = manager.addFile(path: "single-byte.kt", contents: Data([0xFF]))
        #expect(manager.offset(ofLine: 0, utf16Character: 1, in: singleByte) == 1)
        // A three-byte invalid maximal subpart and a real U+FFFD both keep their byte width.
        for (index, bytes) in [[UInt8(0xF0), 0x90, 0x80], [0xEF, 0xBF, 0xBD]].enumerated() {
            let id = manager.addFile(path: "same-width\(index).kt", contents: Data(bytes))
            #expect(manager.offset(ofLine: 0, utf16Character: 1, in: id) == 3)
            #expect(manager.offset(ofLine: 0, utf16Character: Int.max, in: id) == 3)
        }
    }

    @Test
    func testLineColumnReturnsDefaultForEmptyFile() {
        let manager = SourceManager()
        let id = manager.addFile(path: "empty.kt", contents: Data())
        let loc = SourceLocation(file: id, offset: 0)
        #expect(manager.lineColumn(of: loc) == LineColumn(line: 1, column: 1))
    }

    @Test
    func testAddFileByPathThrowsForNonExistentFile() {
        let manager = SourceManager()
        #expect(throws: (any Error).self) { try manager.addFile(path: "/non/existent/file.kt") }
    }

    @Test
    func testNegativeFileIDUsesSafeFallbacks() {
        let manager = SourceManager()
        let negativeID = FileID(rawValue: -1)
        #expect(manager.contents(of: negativeID) == Data())
        #expect(manager.path(of: negativeID) == "")
    }

    @Test
    func testSliceClampsBoundsAndNormalizesInvertedRanges() {
        let manager = SourceManager()
        let id = manager.addFile(path: "slice.kt", contents: Data("abcdef".utf8))

        let sliceA = manager.slice(makeRange(file: id, start: -3, end: 3))
        #expect(String(sliceA) == "abc")

        let sliceB = manager.slice(makeRange(file: id, start: 4, end: 2))
        #expect(String(sliceB) == "")

        let sliceC = manager.slice(makeRange(file: id, start: 2, end: 99))
        #expect(String(sliceC) == "cdef")
    }

    @Test
    func testSliceRejectsMixedFileEndpointsAndRetainsOriginalByteOffsets() {
        let manager = SourceManager()
        let data = Data("p😀éq".utf8).dropFirst()
        let first = manager.addFile(path: "first-slice.kt", contents: data)
        let second = manager.addFile(path: "second-slice.kt", contents: Data("uvwxyz".utf8))
        func range(_ startFile: FileID, _ start: Int, _ endFile: FileID, _ end: Int) -> SourceRange {
            SourceRange(start: SourceLocation(file: startFile, offset: start),
                        end: SourceLocation(file: endFile, offset: end))
        }

        #expect(manager.slice(range(first, 0, first, 6)) == "😀é")
        #expect(manager.slice(range(first, -1, first, 99)) == "😀éq")
        #expect(manager.slice(range(second, 1, second, 3)) == "vw")
        #expect(manager.slice(range(first, 0, second, 6)).isEmpty)
        #expect(manager.slice(range(second, 1, first, 3)).isEmpty)
        #expect(manager.slice(range(first, 0, .invalid, 4)).isEmpty)
        #expect(manager.slice(range(.invalid, 0, first, 4)).isEmpty)
        #expect(manager.contents(of: first) == data)
    }

    // MARK: - Additional Coverage

    @Test
    func testFileIDsOrderingWithMultipleFiles() {
        let manager = SourceManager()
        let id0 = manager.addFile(path: "first.kt", contents: Data("a".utf8))
        let id1 = manager.addFile(path: "second.kt", contents: Data("b".utf8))
        let id2 = manager.addFile(path: "third.kt", contents: Data("c".utf8))

        let ids = manager.fileIDs()
        #expect(ids == [id0, id1, id2], "fileIDs() should return IDs in insertion order")
        #expect(ids.count == 3)

        // Verify each ID maps back to the correct path
        #expect(manager.path(of: ids[0]) == "first.kt")
        #expect(manager.path(of: ids[1]) == "second.kt")
        #expect(manager.path(of: ids[2]) == "third.kt")
    }

    @Test
    func testSliceWithSameStartAndEndReturnsEmpty() {
        let manager = SourceManager()
        let id = manager.addFile(path: "empty-slice.kt", contents: Data("hello".utf8))

        // start == end at various positions should always yield an empty slice
        for offset in [0, 1, 3, 5] {
            let slice = manager.slice(makeRange(file: id, start: offset, end: offset))
            #expect(String(slice) == "", "slice with start == end at offset \(offset) should be empty")
        }
    }

    @Test
    func testSliceSpanningMultipleLines() {
        let manager = SourceManager()
        let source = "line1\nline2\nline3\n"
        let id = manager.addFile(path: "multiline.kt", contents: Data(source.utf8))

        // Slice spanning from the middle of line1 into line2
        // "ine1\nli" -> offsets 1..<8
        let sliceA = manager.slice(makeRange(file: id, start: 1, end: 8))
        #expect(String(sliceA) == "ine1\nli")

        // Slice spanning all three lines
        let sliceB = manager.slice(makeRange(file: id, start: 0, end: 18))
        #expect(String(sliceB) == source)

        // Slice spanning from line2 into line3
        // "line2\nline3\n" -> offsets 6..<18
        let sliceC = manager.slice(makeRange(file: id, start: 6, end: 18))
        #expect(String(sliceC) == "line2\nline3\n")
    }

    @Test
    func testOriginDefaultsToUser() {
        let manager = SourceManager()
        let id = manager.addFile(path: "user.kt", contents: Data("fun main() {}".utf8))
        #expect(manager.origin(of: id) == .user)
        #expect(manager.jvmProvenance(of: id) == nil)
    }

    @Test
    func testOriginCanBeSetToBundledStdlib() {
        let manager = SourceManager()
        let id = manager.addFile(
            path: "__bundled_test.kt",
            contents: Data("package kotlin".utf8),
            origin: .bundledStdlib
        )
        #expect(manager.origin(of: id) == .bundledStdlib)
        #expect(manager.origin(of: id)?.isBundledStdlib == true)
    }

    @Test
    func testOriginCanBeSetToResidualStdlib() {
        let manager = SourceManager()
        let id = manager.addFile(
            path: "__bundled_kotlin_collections_stdlib.kt",
            contents: Data("".utf8),
            origin: .residualStdlib
        )
        #expect(manager.origin(of: id) == .residualStdlib)
        #expect(manager.origin(of: id)?.isBundledStdlib == true)
    }

    @Test
    func testLineColumnWithUnicodeAcrossMultipleLines() {
        let manager = SourceManager()
        // Line 1: "café\n"  (UTF-8: c=1, a=1, f=1, é=2, \n=1 → 6 bytes)
        // Line 2: "日本語\n" (UTF-8: 日=3, 本=3, 語=3, \n=1 → 10 bytes)
        // Line 3: "ok"     (UTF-8: o=1, k=1 → 2 bytes)
        let source = "café\n日本語\nok"
        let id = manager.addFile(path: "unicode-multiline.kt", contents: Data(source.utf8))

        // Offset 0 → Line 1, Column 1 (start of "café")
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 0)) ==
            LineColumn(line: 1, column: 1)
        )

        // Offset 3 → Line 1, Column 4 (before 'é', after "caf")
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 3)) ==
            LineColumn(line: 1, column: 4)
        )

        // Offset 5 → Line 1, Column 5 (after 'é' which is 2 UTF-8 bytes, before '\n')
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 5)) ==
            LineColumn(line: 1, column: 5)
        )

        // Offset 6 → Line 2, Column 1 (start of "日本語")
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 6)) ==
            LineColumn(line: 2, column: 1)
        )

        // Offset 9 → Line 2, Column 2 (after "日", which is 3 UTF-8 bytes)
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 9)) ==
            LineColumn(line: 2, column: 2)
        )

        // Offset 12 → Line 2, Column 3 (after "日本")
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 12)) ==
            LineColumn(line: 2, column: 3)
        )

        // Offset 15 → Line 2, Column 4 (after "日本語", before '\n')
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 15)) ==
            LineColumn(line: 2, column: 4)
        )

        // Offset 16 → Line 3, Column 1 (start of "ok")
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 16)) ==
            LineColumn(line: 3, column: 1)
        )

        // Offset 17 → Line 3, Column 2 (after "o")
        #expect(
            manager.lineColumn(of: SourceLocation(file: id, offset: 17)) ==
            LineColumn(line: 3, column: 2)
        )
    }
}
#endif
