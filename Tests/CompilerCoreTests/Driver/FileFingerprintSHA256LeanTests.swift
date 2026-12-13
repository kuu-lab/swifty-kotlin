@testable import CompilerCore
import Foundation
import Testing

#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif

@Suite
struct FileFingerprintSHA256LeanTests {
    @Test
    func nistVectors() {
        let vectors: [(Data, String)] = [
            (Data(), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
            (Data("abc".utf8), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
            (
                Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8),
                "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
            ),
            (
                Data(repeating: UInt8(ascii: "a"), count: 1_000_000),
                "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
            ),
        ]
        for (input, expected) in vectors {
            let digest = LeanParser.fileSHA256(input)
            #expect(digest.map { String(format: "%02x", $0) }.joined() == expected)
        }
    }

    @Test(arguments: [0, 55, 56, 63, 64, 65, 119, 120, 1_048_575, 1_048_576, 1_048_577])
    func paddingAndLargeInputParity(byteCount: Int) {
        let bytes = Data((0 ..< byteCount + 2).map { index in
            UInt8(truncatingIfNeeded: (index &* 131) ^ (index >> 8))
        })
        let input = bytes[1 ..< byteCount + 1]
        let digest = LeanParser.fileSHA256(input)
        #expect(digest.count == 32)
        #expect(digest == FileFingerprint.cSHA256(input))
        #expect(digest == FileFingerprint.sha256Bytes(input))
        #if canImport(CryptoKit) || canImport(Crypto)
        #expect(digest == Array(SHA256.hash(data: input)))
        #endif
    }
}
