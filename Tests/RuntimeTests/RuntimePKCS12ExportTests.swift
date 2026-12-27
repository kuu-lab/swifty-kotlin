#if canImport(Security)
import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimePKCS12ExportTests {
    // Independent small DER reader for the actual exported structure. It does
    // not share the runtime's private encoder/decoder or print key material.
    private struct DER {
        let tag: UInt8
        let value: [UInt8]

        func children() throws -> [DER] {
            var offset = 0
            var result: [DER] = []
            while offset < value.count {
                try #require(value.count - offset >= 2)
                let tag = value[offset]
                let first = Int(value[offset + 1])
                offset += 2
                var length = first
                if first >= 128 {
                    let count = first & 127
                    try #require(count > 0 && count <= 4 && count <= value.count - offset)
                    length = 0
                    for _ in 0..<count {
                        length = (length << 8) | Int(value[offset])
                        offset += 1
                    }
                }
                try #require(length <= value.count - offset)
                result.append(DER(tag: tag, value: Array(value[offset..<(offset + length)])))
                offset += length
            }
            return result
        }

        func fields(_ expectedCount: Int) throws -> [DER] {
            let result = try children()
            try #require(result.count == expectedCount)
            return result
        }

        func positiveInteger() throws -> Int {
            try #require(tag == 0x02 && !value.isEmpty && value.count <= 4 && value[0] < 128)
            return value.reduce(0) { ($0 << 8) | Int($1) }
        }

        func contentInfoData() throws -> DER {
            let fields = try fields(2)
            #expect(fields[0].tag == 0x06)
            #expect(fields[0].value == [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x07, 0x01])
            #expect(fields[1].tag == 0xa0)
            let octets = try fields[1].fields(1)[0]
            try #require(octets.tag == 0x04)
            return try octets.fields(1)[0]
        }
    }

    @Test func pkcs12ExportUsesSHA256MACAndStrongerPBKDF2AndReloads() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("CompilerBackendTests/Fixtures/java_security_jca.p12")
        let bytes = try Data(contentsOf: fixture)
        let source = RuntimeArrayBox(length: bytes.count)
        source.elements = bytes.map { Int(Int8(bitPattern: $0)) }
        let password = runtimeMakeUTF8StringRaw("storepass") // Existing repository test fixture.
        let wireBuffer = RuntimeArrayBox(length: 65_536)
        let wireLength = __kk_security_pkcs12_load(registerRuntimeObject(source), password, registerRuntimeObject(wireBuffer))
        try #require(wireLength > 12 && wireLength <= wireBuffer.count)
        let wire = RuntimeArrayBox(length: wireLength)
        wire.elements = Array(wireBuffer.elements.prefix(wireLength))

        let output = RuntimeArrayBox(length: 65_536)
        let size = __kk_security_pkcs12_store(password, registerRuntimeObject(wire), registerRuntimeObject(output))
        try #require(size > 0 && size <= output.count)
        let pfxBytes = Array(output.elements.prefix(size)).map { UInt8(truncatingIfNeeded: $0) }
        let pfx = try DER(tag: 0, value: pfxBytes).fields(1)[0]
        try #require(pfx.tag == 0x30)
        let pfxFields = try pfx.fields(3)
        #expect(try pfxFields[0].positiveInteger() == 3)
        let macData = try pfxFields[2].fields(3)
        let digestInfo = try macData[0].fields(2)
        let digestAlgorithm = try digestInfo[0].fields(2)
        #expect(digestAlgorithm[0].tag == 0x06)
        #expect(digestAlgorithm[0].value == [0x60, 0x86, 0x48, 1, 0x65, 3, 4, 2, 1])
        #expect(digestInfo[1].tag == 0x04 && digestInfo[1].value.count == 32)
        #expect(macData[1].tag == 0x04 && macData[1].value.count == 32)
        #expect(try macData[2].positiveInteger() == 300_000)

        let authenticatedSafe = try pfxFields[1].contentInfoData()
        let contentInfo = try authenticatedSafe.fields(1)[0]
        let safeContents = try contentInfo.contentInfoData()
        var shroudedKeys = 0
        for bag in try safeContents.children() {
            let fields = try bag.fields(3)
            let keyBagOID: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 0x0c, 0x0a, 1, 2]
            guard fields[0].value == keyBagOID else { continue }
            shroudedKeys += 1
            let encryptedKey = try fields[1].fields(1)[0]
            let algorithm = try encryptedKey.fields(2)[0].fields(2)
            #expect(algorithm[0].value == [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 5, 13]) // PBES2
            let pbes2 = try algorithm[1].fields(2)
            let kdf = try pbes2[0].fields(2)
            #expect(kdf[0].value == [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 5, 12]) // PBKDF2
            let params = try kdf[1].fields(4)
            #expect(try params[1].positiveInteger() == 300_000)
            #expect(try params[2].positiveInteger() == 32)
            let prf = try params[3].fields(2)
            #expect(prf[0].value == [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 2, 9]) // HMAC-SHA256
            let cipher = try pbes2[1].fields(2)
            #expect(cipher[0].value == [0x60, 0x86, 0x48, 1, 0x65, 3, 4, 1, 42]) // AES-256-CBC
        }
        #expect(shroudedKeys == 1)

        let exported = RuntimeArrayBox(length: size)
        exported.elements = Array(output.elements.prefix(size))
        let restored = RuntimeArrayBox(length: 65_536)
        let restoredLength = __kk_security_pkcs12_load(registerRuntimeObject(exported), password, registerRuntimeObject(restored))
        try #require(restoredLength == wireLength)
        let sameWire = Array(restored.elements.prefix(restoredLength)) == wire.elements
        #expect(sameWire)
    }
}
#endif
