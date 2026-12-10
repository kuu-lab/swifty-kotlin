@testable import CompilerCore
import Foundation
import Testing

@Suite
struct StableFNV1a64Tests {
    @Test
    func matchesKnownEmptyAndAsciiVectors() {
        #expect(StableFNV1a64.hex("") == "cbf29ce484222325")
        #expect(StableFNV1a64.hex("a") == "af63dc4c8601ec8c")
        #expect(StableFNV1a64.hex("hello") == "a430d84680aabd0b")
    }

    @Test
    func hashesUnicodeUtf8Bytes() {
        #expect(StableFNV1a64.hex("é") == "0ac21707b7181e01")
        #expect(StableFNV1a64.hex("🍣") == "ff468238753ed62c")
    }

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

    @Test
    func chunkBoundariesMatchLegacySwift() {
        let bytes = (0 ..< 40_003).map { UInt8(truncatingIfNeeded: $0 * 37 + $0 / 5) }
        let expected = LegacyStableFNV1a64.hex(bytes: bytes)

        for width in [1, 2, 3, 8, 31, 128, 1024] {
            var hasher = StableFNV1a64.Hasher()
            var index = 0
            while index < bytes.count {
                let end = min(index + width, bytes.count)
                hasher.update(bytes: bytes[index ..< end])
                hasher.update(bytes: Data())
                index = end
            }
            #expect(hasher.hexString() == expected, "chunk width: \(width)")
        }
    }
}

private enum LegacyStableFNV1a64 {
    private static let offsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    private static let prime: UInt64 = 0x100_0000_01B3

    static func hex<S: Sequence>(bytes: S) -> String where S.Element == UInt8 {
        var state = offsetBasis
        for byte in bytes {
            state ^= UInt64(byte)
            state &*= prime
        }
        let digits = String(state, radix: 16)
        guard digits.count < 16 else { return digits }
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}
