@testable import CompilerCore
import Foundation
import Testing

extension ZipArchiveTests {
    // IEEE CRC-32 golden values were generated independently with Python's zlib.crc32.
    // Freeze the outputs here so every host runs the same cases without a zlib module.
    private static let singleByteCRC32: [UInt32] = [
        0xD202_EF8D, 0xA505_DF1B, 0x3C0C_8EA1, 0x4B0B_BE37, 0xD56F_2B94, 0xA268_1B02, 0x3B61_4AB8, 0x4C66_7A2E,
        0xDCD9_67BF, 0xABDE_5729, 0x32D7_0693, 0x45D0_3605, 0xDBB4_A3A6, 0xACB3_9330, 0x35BA_C28A, 0x42BD_F21C,
        0xCFB5_FFE9, 0xB8B2_CF7F, 0x21BB_9EC5, 0x56BC_AE53, 0xC8D8_3BF0, 0xBFDF_0B66, 0x26D6_5ADC, 0x51D1_6A4A,
        0xC16E_77DB, 0xB669_474D, 0x2F60_16F7, 0x5867_2661, 0xC603_B3C2, 0xB104_8354, 0x280D_D2EE, 0x5F0A_E278,
        0xE96C_CF45, 0x9E6B_FFD3, 0x0762_AE69, 0x7065_9EFF, 0xEE01_0B5C, 0x9906_3BCA, 0x000F_6A70, 0x7708_5AE6,
        0xE7B7_4777, 0x90B0_77E1, 0x09B9_265B, 0x7EBE_16CD, 0xE0DA_836E, 0x97DD_B3F8, 0x0ED4_E242, 0x79D3_D2D4,
        0xF4DB_DF21, 0x83DC_EFB7, 0x1AD5_BE0D, 0x6DD2_8E9B, 0xF3B6_1B38, 0x84B1_2BAE, 0x1DB8_7A14, 0x6ABF_4A82,
        0xFA00_5713, 0x8D07_6785, 0x140E_363F, 0x6309_06A9, 0xFD6D_930A, 0x8A6A_A39C, 0x1363_F226, 0x6464_C2B0,
        0xA4DE_AE1D, 0xD3D9_9E8B, 0x4AD0_CF31, 0x3DD7_FFA7, 0xA3B3_6A04, 0xD4B4_5A92, 0x4DBD_0B28, 0x3ABA_3BBE,
        0xAA05_262F, 0xDD02_16B9, 0x440B_4703, 0x330C_7795, 0xAD68_E236, 0xDA6F_D2A0, 0x4366_831A, 0x3461_B38C,
        0xB969_BE79, 0xCE6E_8EEF, 0x5767_DF55, 0x2060_EFC3, 0xBE04_7A60, 0xC903_4AF6, 0x500A_1B4C, 0x270D_2BDA,
        0xB7B2_364B, 0xC0B5_06DD, 0x59BC_5767, 0x2EBB_67F1, 0xB0DF_F252, 0xC7D8_C2C4, 0x5ED1_937E, 0x29D6_A3E8,
        0x9FB0_8ED5, 0xE8B7_BE43, 0x71BE_EFF9, 0x06B9_DF6F, 0x98DD_4ACC, 0xEFDA_7A5A, 0x76D3_2BE0, 0x01D4_1B76,
        0x916B_06E7, 0xE66C_3671, 0x7F65_67CB, 0x0862_575D, 0x9606_C2FE, 0xE101_F268, 0x7808_A3D2, 0x0F0F_9344,
        0x8207_9EB1, 0xF500_AE27, 0x6C09_FF9D, 0x1B0E_CF0B, 0x856A_5AA8, 0xF26D_6A3E, 0x6B64_3B84, 0x1C63_0B12,
        0x8CDC_1683, 0xFBDB_2615, 0x62D2_77AF, 0x15D5_4739, 0x8BB1_D29A, 0xFCB6_E20C, 0x65BF_B3B6, 0x12B8_8320,
        0x3FBA_6CAD, 0x48BD_5C3B, 0xD1B4_0D81, 0xA6B3_3D17, 0x38D7_A8B4, 0x4FD0_9822, 0xD6D9_C998, 0xA1DE_F90E,
        0x3161_E49F, 0x4666_D409, 0xDF6F_85B3, 0xA868_B525, 0x360C_2086, 0x410B_1010, 0xD802_41AA, 0xAF05_713C,
        0x220D_7CC9, 0x550A_4C5F, 0xCC03_1DE5, 0xBB04_2D73, 0x2560_B8D0, 0x5267_8846, 0xCB6E_D9FC, 0xBC69_E96A,
        0x2CD6_F4FB, 0x5BD1_C46D, 0xC2D8_95D7, 0xB5DF_A541, 0x2BBB_30E2, 0x5CBC_0074, 0xC5B5_51CE, 0xB2B2_6158,
        0x04D4_4C65, 0x73D3_7CF3, 0xEADA_2D49, 0x9DDD_1DDF, 0x03B9_887C, 0x74BE_B8EA, 0xEDB7_E950, 0x9AB0_D9C6,
        0x0A0F_C457, 0x7D08_F4C1, 0xE401_A57B, 0x9306_95ED, 0x0D62_004E, 0x7A65_30D8, 0xE36C_6162, 0x946B_51F4,
        0x1963_5C01, 0x6E64_6C97, 0xF76D_3D2D, 0x806A_0DBB, 0x1E0E_9818, 0x6909_A88E, 0xF000_F934, 0x8707_C9A2,
        0x17B8_D433, 0x60BF_E4A5, 0xF9B6_B51F, 0x8EB1_8589, 0x10D5_102A, 0x67D2_20BC, 0xFEDB_7106, 0x89DC_4190,
        0x4966_2D3D, 0x3E61_1DAB, 0xA768_4C11, 0xD06F_7C87, 0x4E0B_E924, 0x390C_D9B2, 0xA005_8808, 0xD702_B89E,
        0x47BD_A50F, 0x30BA_9599, 0xA9B3_C423, 0xDEB4_F4B5, 0x40D0_6116, 0x37D7_5180, 0xAEDE_003A, 0xD9D9_30AC,
        0x54D1_3D59, 0x23D6_0DCF, 0xBADF_5C75, 0xCDD8_6CE3, 0x53BC_F940, 0x24BB_C9D6, 0xBDB2_986C, 0xCAB5_A8FA,
        0x5A0A_B56B, 0x2D0D_85FD, 0xB404_D447, 0xC303_E4D1, 0x5D67_7172, 0x2A60_41E4, 0xB369_105E, 0xC46E_20C8,
        0x7208_0DF5, 0x050F_3D63, 0x9C06_6CD9, 0xEB01_5C4F, 0x7565_C9EC, 0x0262_F97A, 0x9B6B_A8C0, 0xEC6C_9856,
        0x7CD3_85C7, 0x0BD4_B551, 0x92DD_E4EB, 0xE5DA_D47D, 0x7BBE_41DE, 0x0CB9_7148, 0x95B0_20F2, 0xE2B7_1064,
        0x6FBF_1D91, 0x18B8_2D07, 0x81B1_7CBD, 0xF6B6_4C2B, 0x68D2_D988, 0x1FD5_E91E, 0x86DC_B8A4, 0xF1DB_8832,
        0x6164_95A3, 0x1663_A535, 0x8F6A_F48F, 0xF86D_C419, 0x6609_51BA, 0x110E_612C, 0x8807_3096, 0xFF00_0000,
    ]

    @Test
    func leanCRCMatchesTableAroundOneMegabyteBoundary() {
        let cases: [(Int, UInt32)] = [
            ((1 << 20) - 1, 0x3947_40F6),
            (1 << 20, 0x26EF_1D9C),
            ((1 << 20) + 1, 0x2B9D_DFFF),
        ]
        for (count, expected) in cases {
            let bytes = (0 ..< count).map { UInt8(truncatingIfNeeded: $0 * 31 &+ $0 >> 3) }
            #expect(ZipArchive.crc32(bytes) == expected)
        }
    }

    @Test
    func leanCRCMatchesTableAcrossChunkAndByteMisalignment() {
        // Sizes crossing the 64 KiB Lean chunk boundary at every 8-byte phase.
        let expectedCRCs: [UInt32] = [
            0xD388_BDFB, 0x8FB9_7C32, 0xF454_665D, 0x5E25_C718,
            0xC65D_9605, 0xD2C4_B21B, 0xB1D6_47E6, 0x05BE_EB24,
        ]
        for (misalignment, expected) in expectedCRCs.enumerated() {
            let count = 64 * 1024 + misalignment + 1
            let bytes = (0 ..< count).map { UInt8(truncatingIfNeeded: $0 ^ ($0 >> 5)) }
            #expect(ZipArchive.crc32(bytes) == expected)
        }
    }

    @Test
    func leanCRCMatchesTableForEveryByteValue() {
        var bytes: [UInt8] = []
        for round in 0 ..< 4 {
            for value in 0 ..< 256 {
                bytes.append(UInt8(value))
            }
            // Shift the phase so values land on different 8-byte alignments.
            bytes.append(UInt8(round))
        }
        #expect(ZipArchive.crc32(bytes) == 0x5031_FD7C)
        #expect(ZipArchive.crc32([]) == 0)
        for (value, expected) in Self.singleByteCRC32.enumerated() {
            #expect(ZipArchive.crc32([UInt8(value)]) == expected)
        }
    }

    @Test
    func leanCRCMatchesTableOnRealKlibFixture() throws {
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo.klib")
        guard FileManager.default.fileExists(atPath: fixtureURL.path) else {
            return
        }
        let bytes = Array(try Data(contentsOf: fixtureURL))
        #expect(ZipArchive.crc32(bytes) == 0xC72E_144B)
        let archive = try ZipArchive(bytes: bytes)
        // CRC validation inside contents(of:) exercises the production path.
        for entry in archive.entries where !entry.isDirectory {
            _ = try archive.contents(of: entry)
        }
    }
}

extension ZipArchiveTests {
    @Test
    func directoryPreservesOrderAndUsesLastMatchingName() throws {
        var builder = ZipBuilder()
        builder.addStored("caf\u{E9}", "first")
        builder.addStored("dir/", "")
        builder.addStored("cafe\u{301}", "second")
        builder.addStored("caf\u{E9}", "last")
        let archive = try ZipArchive(bytes: builder.build())

        #expect(archive.entries.map { Array($0.name.utf8) } == [
            Array("caf\u{E9}".utf8), Array("dir/".utf8), Array("cafe\u{301}".utf8), Array("caf\u{E9}".utf8),
        ])
        #expect(archive.entries.map(\.dataRange) == [35 ..< 40, 74 ..< 74, 110 ..< 116, 151 ..< 155])
        #expect(archive.entries[1].isDirectory)
        let last = try #require(archive.entry(named: "cafe\u{301}"))
        #expect(try archive.contents(of: last) == Array("last".utf8))
        #expect(archive.entry(named: "missing") == nil)
    }

    @Test
    func emptyDirectoryWithMaximumLengthComment() throws {
        var bytes = ZipBuilder().build()
        bytes[20] = 0xFF
        bytes[21] = 0xFF
        bytes.append(contentsOf: repeatElement(0, count: 65_535))
        // A later signature inside the comment has the wrong comment length.
        let fakeEnd = bytes.count - 22
        bytes.replaceSubrange(fakeEnd ..< fakeEnd + 4, with: [0x50, 0x4B, 0x05, 0x06])
        bytes[fakeEnd + 4] = 1
        bytes[fakeEnd + 20] = 1

        #expect(try ZipArchive(bytes: ZipBuilder().build()).entries.isEmpty)
        #expect(try ZipArchive(bytes: bytes).entries.isEmpty)
    }

    @Test
    func directoryAndLocalHeaderPreserveFailureKinds() {
        var builder = ZipBuilder()
        builder.addStored("a", "data")
        let original = builder.build()
        let directory = 35
        let end = original.count - 22

        let mutations: [(Int, UInt8, KlibFormatError)] = [
            (end + 15, 0xFF, .truncatedArchive),
            (end + 4, 1, .unsupportedMultiDisk),
            (directory, 0, .truncatedArchive),
            (directory + 29, 0xFF, .truncatedArchive),
            (directory + 21, 0xFF, .truncatedArchive),
            (0, 0, .corruptLocalHeader("a")),
            (29, 0xFF, .truncatedArchive),
        ]
        for (offset, byte, error) in mutations {
            var bytes = original
            bytes[offset] = byte
            #expect(throws: error) { try ZipArchive(bytes: bytes) }
        }

        var zip64 = original
        zip64.replaceSubrange(directory + 20 ..< directory + 24, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: KlibFormatError.unsupportedZip64) { try ZipArchive(bytes: zip64) }
        #expect(throws: KlibFormatError.notAZipArchive) { try ZipArchive(bytes: []) }
        #expect(throws: KlibFormatError.notAZipArchive) { try ZipArchive(bytes: Array(original.dropLast())) }
    }

    @Test
    func extraFieldShiftsPayloadBounds() throws {
        var builder = ZipBuilder()
        builder.addStored("a.txt", "payload", extra: [0x55, 0x54, 0x05, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05])
        let archive = try ZipArchive(bytes: builder.build())
        let entry = try #require(archive.entry(named: "a.txt"))
        // 30 (fixed local header) + 5 (name) + 9 (extra) ..< +7 (payload)
        #expect(entry.dataRange == 44 ..< 51)
        #expect(try archive.contents(of: entry) == Array("payload".utf8))
    }

    @Test
    func centralValuesAuthoritativeOverLocalHeaderFields() throws {
        var builder = ZipBuilder()
        builder.addStored("a.txt", "payload")
        var bytes = builder.build()
        // Corrupt the local header's method, crc, and sizes: the central
        // directory values are authoritative for payload boundaries, matching
        // the pre-migration Swift implementation.
        bytes[8] = 99 // local method
        bytes[14] ^= 0xFF // local crc low byte
        bytes[18] = 0 // local compressed size low byte
        bytes[22] = 0 // local uncompressed size low byte
        let archive = try ZipArchive(bytes: bytes)
        let entry = try #require(archive.entry(named: "a.txt"))
        #expect(entry.compressionMethod == 0)
        #expect(entry.dataRange == 35 ..< 42)
        #expect(try archive.contents(of: entry) == Array("payload".utf8))
    }

    @Test
    func incompletePackedFixtureHasNoEndRecord() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo.klib")
        let bytes = try Data(contentsOf: fixture)
        #expect(throws: KlibFormatError.notAZipArchive) { try ZipArchive(data: bytes.dropLast()) }
    }
}
