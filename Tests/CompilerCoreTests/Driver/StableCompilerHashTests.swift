@testable import CompilerCore
import Foundation
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite
struct StableFNV1a64Tests {
    @Test
    func digestReturnsRawUInt64Vectors() {
        #expect(StableFNV1a64.digest("hello") == 0xA430_D846_80AA_BD0B)
        #expect(StableFNV1a64.digest(bytes: Data([0x00, 0xFF])) == 0x0831_C907_B4EA_2B60)

        var hasher = StableFNV1a64.Hasher()
        hasher.update(bytes: "he".utf8)
        #expect(hasher.digest() == StableFNV1a64.digest("he"))
        hasher.update(bytes: "llo".utf8)
        #expect(hasher.digest() == 0xA430_D846_80AA_BD0B)
    }

    @Test
    func singlePassSequenceMatchesContiguousBytesAcrossChunks() {
        let bytes = (0 ..< 32_769).map { UInt8(truncatingIfNeeded: $0) }
        var iterator = bytes.makeIterator()
        let stream = AnyIterator { iterator.next() }
        let digest = StableFNV1a64.digest(bytes: stream)
        #expect(digest == StableFNV1a64.digest(bytes: bytes))
        #expect(iterator.next() == nil)
    }

    @Test
    func zeroPadsLeadingZeroHashesByDefault() {
        let value = "leading-zero-200"

        #expect(StableFNV1a64.hex(value) == "0fc5ecb561a3e7f9")
        #expect(StableFNV1a64.hex(value).count == 16)
        #expect(StableFNV1a64.hex(value, zeroPadded: false) == "fc5ecb561a3e7f9")
    }

    @Test
    func chunkedUpdatesMatchKnownPathAndContentVector() {
        var hasher = StableFNV1a64.Hasher()
        hasher.update(bytes: "__bundled_src/Δ.kt".utf8)
        hasher.update(bytes: Data())
        hasher.update(bytes: Data([0x00, 0xFF]))
        hasher.update(bytes: "KSwiftK".utf8)

        #expect(hasher.hexString() == "f7ee940f3114043a")
    }

    @Test
    func intermediateHexStringKeepsPendingBytes() {
        var hasher = StableFNV1a64.Hasher()
        hasher.update(bytes: "he".utf8)

        #expect(hasher.hexString() == StableFNV1a64.hex("he"))

        hasher.update(bytes: "llo".utf8)
        #expect(hasher.hexString() == StableFNV1a64.hex("hello"))
    }
}

#if canImport(Testing)
@Suite
struct JVMNameHashTests {
    @Test(arguments: [
        (String(repeating: "a", count: 55), "7xdytt8"),
        (String(repeating: "a", count: 56), "OwyKxwM"),
        (String(repeating: "a", count: 63), "sGUh85E"),
        (String(repeating: "a", count: 64), "AUhC1IA"),
        ("é☃𐍈", "zmFwqPc"),
        ("", "1B2M2Y8"),
        ("abc", "kAFQmDw"),
    ])
    func suffixMatchesIndependentMD5Vectors(input: String, expected: String) {
        #expect(JVMNameHash.suffix(input) == expected)
    }
}
#endif

@Suite
struct StreamingSHA256Tests {
    @Test
    func descriptorDigestMatchesKnownAndOneShotVectors() throws {
        let fm = FileManager.default
        let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: url) }
        let vectors: [(Data, String)] = [
            (Data(), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
            (Data("abc".utf8), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
            (Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8),
             "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"),
        ]
        for (data, expected) in vectors {
            #expect(FileFingerprint.sha256Hex(data) == expected)
            try data.write(to: url)
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            for chunk in [1, 7, 55, 56, 63, 64, 65, 4093, 65536] {
                try handle.seek(toOffset: 0)
                #expect(FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor, chunkSize: chunk) == expected)
                #expect(try handle.offset() == UInt64(data.count))
            }
        }

        for length in [0, 1, 55, 56, 57, 63, 64, 65, 119, 120, 127, 128, 129, 4_097, 65_535, 65_536, 65_537] {
            let data = Data((0..<length).map { UInt8(truncatingIfNeeded: $0 &* 131) })
            let expected = FileFingerprint.sha256Hex(data)
            #expect(FileFingerprint.cSHA256(data).map { String(format: "%02x", $0) }.joined() == expected)
            try data.write(to: url)
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            for chunk in [7, 55, 56, 63, 64, 65, 4093, 65536] {
                try handle.seek(toOffset: 0)
                #expect(FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor, chunkSize: chunk) == expected)
                #expect(try handle.offset() == UInt64(length))
            }
        }
    }

    @Test
    func descriptorDigestPreservesIdentityAndCurrentOffset() throws {
        let fm = FileManager.default
        let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: url) }
        try Data("old-content".utf8).write(to: url)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        // The opened descriptor still names the old file after atomic rename.
        try Data("new-content".utf8).write(to: url, options: .atomic)
        try handle.seek(toOffset: 4)
        #expect(FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor)
                == FileFingerprint.sha256Hex(Data("content".utf8)))
        #expect(try handle.offset() == 11)
        try handle.seek(toOffset: 0)
        #expect(FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor)
                == FileFingerprint.sha256Hex(Data("old-content".utf8)))
        #expect(FileFingerprint.sha256Hex(fileDescriptor: -1) == nil)
        #expect(FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor, chunkSize: 0) == nil)
        #expect(FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor, chunkSize: 65537) == nil)
        #expect(try handle.offset() == 11)
    }

    @Test
    func descriptorReadFailureAfterPartialInputDoesNotReturnDigest() throws {
        // A nonblocking pipe lets the test read a prefix, then EAGAIN without
        // any child process, signal handler, or external input.
        var descriptors = [Int32](repeating: -1, count: 2)
        let created = pipe(&descriptors)
        try #require(created == 0)
        defer {
            _ = close(descriptors[0])
            _ = close(descriptors[1])
        }
        let flags = fcntl(descriptors[0], F_GETFL)
        try #require(flags >= 0)
        try #require(fcntl(descriptors[0], F_SETFL, flags | O_NONBLOCK) == 0)
        let prefix = Data([1, 2, 3])
        let written = prefix.withUnsafeBytes {
            write(descriptors[1], $0.baseAddress, $0.count)
        }
        try #require(written == prefix.count)
        #expect(FileFingerprint.sha256Hex(fileDescriptor: descriptors[0], chunkSize: 2) == nil)
    }

    @Test
    func sparseDescriptorDigestDoesNotRequireWholeFileData() throws {
        let fm = FileManager.default
        let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: url) }
        try Data().write(to: url)
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }

        // 16 MiB zero-filled hole followed by one byte. No full-file Data is
        // constructed in the fixture; expected digest is pinned independently.
        let holeSize: UInt64 = 16 * 1024 * 1024
        try handle.truncate(atOffset: holeSize)
        try handle.seek(toOffset: holeSize)
        try handle.write(contentsOf: Data([0x5a]))
        let expected = "aef064bbbfb7c98946a424ab14cbea3a4534b7f9d571ce5be5507678bfb17012"
        for chunk in [4093, 32768, 65536] {
            try handle.seek(toOffset: 0)
            #expect(FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor, chunkSize: chunk) == expected)
            #expect(try handle.offset() == holeSize + 1)
        }
    }
}
