@testable import CompilerCore
import Foundation
import Testing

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
