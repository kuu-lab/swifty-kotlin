#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension FileFingerprintTests {
    @Test
    func fingerprintsBorrowOnlyTheSelectedBytesAcrossWordAndBlockBoundaries() {
        let bytes = Data(0...UInt8.max)
        let vectors = [
            (0, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
            (1, "4bf5122f344554c53bde2ebb8cd2b7e3d1600ad631c385a5d7cce23c7785459a"),
            (3, "039058c6f2c0cb492c533b0a4d14ef77cc0f78abccced5287d84a1a2011cfb81"),
            (4, "9f64a747e1b97f131fabb6b447296c9b6f0201e79fb3c5356e6c77e89b6a806a"),
            (55, "e87b25305254cd03a1ab3d2ce92986a903c4fbc0c76db2e52a26f88b0a97ce10"),
            (56, "f0ece3bff9d99a790383a7141cff604926d83a7d1d8336f29afa4523079378a5"),
            (63, "7018ebfc63acba9d5c72a3d468176cf6944d46c60d15bfbc925a5cecb2e36cf8"),
            (64, "20a7ec84684f7fe124cb3727d049734ab0b7da2f52fcafbcef989ecfd91e870b"),
            (65, "47e9b736f9001fab14640d9c915574c20669621520371f05a4b50906020dc49f"),
            (129, "b5baf29ea8ef57ade36b68a46f56642328e9712477b58c4b5ba42521081680d8"),
        ]
        for (count, expected) in vectors {
            let slice = bytes[1 ..< (1 + count)]
            let fingerprint = FileFingerprint.compute(for: "/slice.kt", contents: slice)
            #expect(fingerprint.contentHash == expected)
        }
    }
}
#endif
