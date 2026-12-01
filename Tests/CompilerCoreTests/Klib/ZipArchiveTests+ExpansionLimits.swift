@testable import CompilerCore
import Testing

extension ZipArchiveTests {
    @Test
    func checksEntryAndTotalExpansionBeforeReadingContents() throws {
        var builder = ZipBuilder()
        builder.addStored("a", "ab")
        builder.addDeflated("b", compressed: [0x01, 0x01, 0x00, 0xFE, 0xFF, 0x41], uncompressed: [0x41])
        let bytes = builder.build()

        #expect(throws: KlibFormatError.archiveExpansionLimit("entry 'a' exceeds 1 bytes")) {
            try ZipArchive(bytes: bytes, maximumEntryBytes: 1, maximumTotalBytes: 3)
        }
        #expect(throws: KlibFormatError.archiveExpansionLimit("archive exceeds 2 bytes")) {
            try ZipArchive(bytes: bytes, maximumEntryBytes: 2, maximumTotalBytes: 2)
        }
        let archive = try ZipArchive(bytes: bytes, maximumEntryBytes: 2, maximumTotalBytes: 3)
        let entry = try #require(archive.entry(named: "b"))
        #expect(try archive.contents(of: entry) == [0x41])
    }
}
