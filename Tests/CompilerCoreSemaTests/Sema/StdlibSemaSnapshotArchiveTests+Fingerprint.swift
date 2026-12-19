#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension StdlibSemaSnapshotArchiveTests {
    @Test
    func fingerprintPreservesCompositeFormat() {
        #expect(StdlibSemaSnapshotArchive.fingerprint(Data("metadata".utf8)) == "8-28475f88f42fd020-7e5e866412912cf")
    }

    @Test
    func fingerprintHandlesEmptyAllBytesAndChunkBoundaries() {
        let allBytes = Data(UInt8.min ... UInt8.max)
        // Four 16 KiB FNV chunks plus a three-byte tail. The second hash
        // lane marshals the entire byte buffer in one scan instead.
        let longInput = Data((0 ..< 65_539).map { UInt8(truncatingIfNeeded: $0 ^ ($0 >> 8)) })
        #expect(StdlibSemaSnapshotArchive.fingerprint(Data()) == "0-cbf29ce484222325-9e3779b97f4a7c15")
        #expect(StdlibSemaSnapshotArchive.fingerprint(allBytes) == "256-4242dc5249c33625-4691fa411a25f603")
        #expect(StdlibSemaSnapshotArchive.fingerprint(longInput) == "65539-ca2ee8bb7de37928-2b627ca11b93f584")
    }

    @Test
    func sameLengthMetadataChangeInvalidatesSnapshot() throws {
        let dir = try makeFakeArtifact(inlineMangledNames: ["alpha_inline"])
        defer { try? FileManager.default.removeItem(at: dir) }

        try StdlibSemaSnapshotArchive.write(forArtifactAt: dir.path, target: target)
        let metadataURL = dir.appendingPathComponent("metadata.bin")
        let metadata = try Data(contentsOf: metadataURL)
        let snapshot = try #require(load(artifact: dir))
        #expect(snapshot.metadataFingerprint == legacyFingerprint(metadata))

        var modifiedMetadata = metadata
        modifiedMetadata[modifiedMetadata.startIndex] ^= 1
        try modifiedMetadata.write(to: metadataURL)
        #expect(load(artifact: dir) == nil)

        try metadata.write(to: metadataURL)
        #expect(load(artifact: dir)?.metadataFingerprint == snapshot.metadataFingerprint)
    }

    private func legacyFingerprint(_ data: Data) -> String {
        var first: UInt64 = 0xcbf29ce484222325
        var second: UInt64 = 0x9e3779b97f4a7c15
        for byte in data {
            first = (first ^ UInt64(byte)) &* 0x100000001b3
            second ^= UInt64(byte) &+ 0x9e3779b97f4a7c15 &+ (second << 6) &+ (second >> 2)
        }
        return "\(data.count)-\(String(first, radix: 16))-\(String(second, radix: 16))"
    }
}
#endif
