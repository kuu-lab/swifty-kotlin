@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ContentAddressedEntryHeaderTests {
    enum Fixture: String, CaseIterable {
        case valid, emptyPayload, missing, wrongMagic, truncatedMagic, truncatedDigest, truncatedSeparator
        case uppercaseHex, invalidUTF8, missingMagicNewline, missingDigestNewline, extraDigestByte, tamperedPayload

        var payload: Data {
            self == .emptyPayload ? Data() : Data([0x00, 0xFF, 0x0A, 0x61])
        }

        var expected: Data? {
            switch self {
            case .valid, .emptyPayload: payload
            default: nil
            }
        }

        func entry(from original: Data) -> Data? {
            var entry = original
            switch self {
            case .valid, .emptyPayload: break
            case .missing: return nil
            case .wrongMagic: entry[0] ^= 1
            case .truncatedMagic: return Data(entry.prefix(8))
            case .truncatedDigest: return Data(entry.prefix(72))
            case .truncatedSeparator: return Data(entry.prefix(73))
            case .uppercaseHex:
                let uppercase = String(decoding: entry[9 ..< 73], as: UTF8.self).uppercased()
                entry.replaceSubrange(9 ..< 73, with: uppercase.utf8)
            case .invalidUTF8: entry[9] = 0xFF
            case .missingMagicNewline: entry.remove(at: 8)
            case .missingDigestNewline: entry.remove(at: 73)
            case .extraDigestByte: entry.insert(0x30, at: 73)
            case .tamperedPayload: entry[74] ^= 1
            }
            return entry
        }
    }

    @Test(arguments: Fixture.allCases)
    func preservesEntryBytesAndLoadStatistics(_ fixture: Fixture) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ContentAddressedStore(rootPath: root.path)
        let key = String(repeating: "a", count: 64)
        let storedEntry = root.appendingPathComponent("aa").appendingPathComponent(key)
        let legacyEntry = Data("KSWKCAS1\n\(FileFingerprint.sha256Hex(fixture.payload))\n".utf8) + fixture.payload

        #expect(store.store(key: key, payload: fixture.payload))
        #expect(try Data(contentsOf: storedEntry) == legacyEntry)

        let entry = fixture.entry(from: legacyEntry)
        if let entry {
            try entry.write(to: storedEntry)
        } else {
            try FileManager.default.removeItem(at: storedEntry)
        }

        let legacyPayload = entry.flatMap(legacyLoad)
        #expect(legacyPayload == fixture.expected)
        #expect(store.load(key: key) == legacyPayload)
        #expect(store.statistics == .init(
            hits: legacyPayload == nil ? 0 : 1,
            misses: legacyPayload == nil ? 1 : 0,
            corrupted: entry != nil && legacyPayload == nil ? 1 : 0,
            stores: 1
        ))
        #expect(store.contains(key: key) == (legacyPayload != nil))
    }

    private func legacyLoad(_ entry: Data) -> Data? {
        let magic = Data("KSWKCAS1\n".utf8)
        let digestEnd = magic.count + 64
        guard entry.count > digestEnd, entry.prefix(magic.count) == magic, entry[digestEnd] == 0x0A else {
            return nil
        }
        let payload = Data(entry.dropFirst(digestEnd + 1))
        let recorded = String(decoding: entry[magic.count ..< digestEnd], as: UTF8.self)
        return FileFingerprint.sha256Hex(payload) == recorded ? payload : nil
    }
}
