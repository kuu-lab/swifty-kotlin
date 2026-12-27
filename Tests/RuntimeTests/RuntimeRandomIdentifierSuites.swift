#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

@Suite(.serialized)
struct RuntimeSecureRandomTests {
    private func runtimeArrayInts(_ raw: Int) -> [Int] {
        runtimeArrayBox(from: raw)?.elements ?? []
    }

    @Test
    func testSecureRandomGenerateSeedProducesRequestedLength() {
        let secure = __kk_secure_random_get_instance()
        let bytes = runtimeArrayInts(__kk_secure_random_generate_seed(secure, 8))

        #expect(bytes.count == 8)
    }

    @Test
    func testSecureRandomSetSeedKeepsOutputNonDeterministic() {
        // setSeed must only supplement entropy (java.security semantics): two
        // instances seeded identically still draw from the CSPRNG, so equal
        // output would mean a deterministic stream replaced it (KUU-790).
        let a = __kk_secure_random_get_instance()
        let b = __kk_secure_random_get_instance()
        _ = __kk_secure_random_set_seed(a, 12345)
        _ = __kk_secure_random_set_seed(b, 12345)

        let first = runtimeArrayInts(__kk_secure_random_generate_seed(a, 32))
        let second = runtimeArrayInts(__kk_secure_random_generate_seed(b, 32))

        #expect(first != second)
    }

    @Test
    func testSecureRandomBoxDoesNotWireUpDeterministicPRNG() throws {
        // Structural lint: the SecureRandomBox class body in
        // Sources/Runtime/RuntimeRandom.swift must not store or invoke the
        // deterministic xorshift64* SeededRandomBox. Reintroducing it would
        // let setSeed swap the CSPRNG for a reproducible stream (KUU-790).
        let thisFile = URL(fileURLWithPath: #filePath)
        let runtimeRandomURL = thisFile
            .deletingLastPathComponent()  // RuntimeTests/
            .deletingLastPathComponent()  // Tests/
            .deletingLastPathComponent()  // package root
            .appendingPathComponent("Sources/Runtime/RuntimeRandom.swift")
        let source = try String(contentsOf: runtimeRandomURL, encoding: .utf8)

        let classDecl = try #require(
            source.range(of: "final class SecureRandomBox"),
            "SecureRandomBox declaration not found — the runtime layout changed and this lint needs updating"
        )
        let rest = source[classDecl.lowerBound...]
        // The class is declared at top level, so its body ends at the first
        // closing brace at the start of a line.
        let bodyEnd = rest.range(of: "\n}")?.lowerBound ?? rest.endIndex
        let classBody = rest[..<bodyEnd]

        #expect(
            !classBody.contains("Seeded" + "RandomBox"),
            "SecureRandomBox must not reference the deterministic SeededRandomBox"
        )
    }

    @Test
    func testSecureRandomNextBytesUsesInputLength() {
        let secure = __kk_secure_random_get_instance()
        let input = registerRuntimeObject(RuntimeArrayBox(length: 5))
        let output = runtimeArrayInts(__kk_secure_random_next_bytes(secure, input))

        #expect(output.count == 5)
    }
}

@Suite(.serialized)
struct RuntimeUuidBridgeTests {
    private func uuidBits(_ raw: Int) -> (msb: Int64, lsb: Int64)? {
        guard let box = runtimeArrayBox(from: raw), box.elements.count >= 4 else {
            return nil
        }
        return (Int64(box.elements[2]), Int64(box.elements[3]))
    }

    private func uuidVersion(_ bits: (msb: Int64, lsb: Int64)) -> Int {
        Int((UInt64(bitPattern: bits.msb) >> 12) & 0x0f)
    }

    private func uuidVariant(_ bits: (msb: Int64, lsb: Int64)) -> Int {
        let topThreeBits = (UInt64(bitPattern: bits.lsb) >> 61) & 0x07
        switch topThreeBits {
        case 0...3: return 0
        case 4...5: return 2
        case 6: return 6
        default: return 7
        }
    }

    @Test
    func testRandomBridgeReturnsVersion4UuidObject() throws {
        let raw = __kk_uuid_random()
        let bits = try #require(uuidBits(raw))

        #expect(uuidVersion(bits) == 4)
        #expect(uuidVariant(bits) == 2)
    }

    /// fromLongs must round-trip (UInt64.max, UInt64.max) without truncation.
    @Test
    func testFromLongsBridgeRoundTripsMaxBits() throws {
        let allOnes = Int(bitPattern: UInt.max)
        let bits = try #require(uuidBits(__kk_uuid_fromLongs(allOnes, allOnes)))
        #expect(UInt64(bitPattern: bits.msb) == UInt64.max)
        #expect(UInt64(bitPattern: bits.lsb) == UInt64.max)
    }

    @Test
    func testToKotlinUuidCopiesTwoLongObjectShape() throws {
        let source = __kk_uuid_random()
        let converted = kk_uuid_toKotlinUuid(source)

        let sourceBits = try #require(uuidBits(source))
        let convertedBits = try #require(uuidBits(converted))
        #expect(sourceBits.msb == convertedBits.msb)
        #expect(sourceBits.lsb == convertedBits.lsb)
    }

    @Test
    func testToKotlinUuidReturnsDistinctObjectHandle() {
        let source = __kk_uuid_random()
        let converted = kk_uuid_toKotlinUuid(source)

        #expect(converted != source, "toKotlinUuid must return a distinct object handle")
    }

    @Test
    func testToKotlinUuidNullReceiverReturnsAllZeroUuid() throws {
        let converted = kk_uuid_toKotlinUuid(0)

        #expect(converted != 0, "null receiver must not produce a zero handle")
        let bits = try #require(uuidBits(converted))
        #expect(bits.msb == 0)
        #expect(bits.lsb == 0)
    }
}
#endif
