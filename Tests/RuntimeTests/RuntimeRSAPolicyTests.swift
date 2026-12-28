#if canImport(Security)
import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeRSAPolicyTests {
    @Test func rsaRejectsWeakSizesAndSHA1ButRetainsSHA2() throws {
        let privateBuffer = RuntimeArrayBox(length: 8192)
        let publicBuffer = RuntimeArrayBox(length: 8192)
        let privateRaw = registerRuntimeObject(privateBuffer)
        let publicRaw = registerRuntimeObject(publicBuffer)

        for size in [512, 1024, 1984, 2049] {
            #expect(__kk_security_rsa_generate_key_pair(size, privateRaw, publicRaw) == -1)
        }
        #expect(privateBuffer.elements.allSatisfy { $0 == 0 })
        #expect(publicBuffer.elements.allSatisfy { $0 == 0 })

        // Generate an ephemeral in-memory test key. Do not print or persist it.
        let packed = __kk_security_rsa_generate_key_pair(2048, privateRaw, publicRaw)
        try #require(packed > 0)
        let lengths = UInt64(packed)
        let privateLength = Int(lengths & 0xffff_ffff)
        let publicLength = Int(lengths >> 32)
        try #require(privateLength > 0 && privateLength <= privateBuffer.count)
        try #require(publicLength > 0 && publicLength <= publicBuffer.count)
        let privateKey = RuntimeArrayBox(length: privateLength)
        privateKey.elements = Array(privateBuffer.elements.prefix(privateLength))
        let publicKey = RuntimeArrayBox(length: publicLength)
        publicKey.elements = Array(publicBuffer.elements.prefix(publicLength))
        let keyRaw = registerRuntimeObject(privateKey)
        let verifyRaw = registerRuntimeObject(publicKey)
        let input = RuntimeArrayBox(length: 3)
        input.elements = [1, 2, 3]
        let inputRaw = registerRuntimeObject(input)
        let output = RuntimeArrayBox(length: 512)
        let outputRaw = registerRuntimeObject(output)

        for name in ["SHA1withRSA", "sha-1_with rsa"] {
            let algorithm = runtimeMakeUTF8StringRaw(name)
            #expect(__kk_security_rsa_sign(algorithm, keyRaw, inputRaw, outputRaw) == -1)
            #expect(__kk_security_rsa_verify(algorithm, verifyRaw, inputRaw, outputRaw) == -1)
        }
        #expect(output.elements.allSatisfy { $0 == 0 })
        for name in ["SHA256withRSA", "sha-384_with rsa", "SHA512withRSA"] {
            let algorithm = runtimeMakeUTF8StringRaw(name)
            let length = __kk_security_rsa_sign(algorithm, keyRaw, inputRaw, outputRaw)
            try #require(length == 256)
            let signature = RuntimeArrayBox(length: length)
            signature.elements = Array(output.elements.prefix(length))
            let signatureRaw = registerRuntimeObject(signature)
            #expect(__kk_security_rsa_verify(algorithm, verifyRaw, inputRaw, signatureRaw) == 1)
        }
    }
}
#endif
