@testable import CompilerCore
import Testing

@Suite
struct InflateBackReferenceCopyLeanParityTests {
    private typealias CopyResult = LeanParser.KlibBackReferenceCopyResult

    private static func copied(
        output: [UInt8],
        length: Int,
        distance: Int,
        remaining: Int
    ) throws -> CopyResult {
        try #require(LeanParser.klibBackReferenceCopy(
            output: output,
            length: length,
            distance: distance,
            outputRemaining: remaining
        ))
    }

    private static func legacyCopied(
        output: [UInt8],
        length: Int,
        distance: Int,
        remaining: Int
    ) -> CopyResult {
        guard distance > 0, distance <= output.count else { return .distanceExceedsOutput }
        guard length <= remaining else { return .outputLimit }
        var appended: [UInt8] = []
        appended.reserveCapacity(length)
        var current = output
        let sourceStart = current.count - distance
        for index in 0 ..< length {
            let byte = current[sourceStart + index]
            current.append(byte)
            appended.append(byte)
        }
        return .success(appended)
    }

    @Test
    func distanceOneAndOverlappingCopiesMatchLegacy() throws {
        #expect(try Self.copied(output: [0x41], length: 258, distance: 1, remaining: 258)
            == .success(Array(repeating: 0x41, count: 258)))
        #expect(try Self.copied(output: [0x61, 0x62, 0x63], length: 5, distance: 2, remaining: 5)
            == .success([0x62, 0x63, 0x62, 0x63, 0x62]))
        #expect(try Self.copied(output: [0x61, 0x62, 0x63, 0x64], length: 9, distance: 4, remaining: 9)
            == .success([0x61, 0x62, 0x63, 0x64, 0x61, 0x62, 0x63, 0x64, 0x61]))
    }

    @Test
    func longDistanceCopiesOnlyNeededPrefix() throws {
        let output = (0 ..< 300).map { UInt8(($0 * 37 + 11) & 0xFF) }
        let expected = (5 ..< 15).map { UInt8(($0 * 37 + 11) & 0xFF) }
        #expect(try Self.copied(output: output, length: 10, distance: 295, remaining: 10)
            == .success(expected))
        #expect(try Self.copied(output: output, length: 1, distance: 300, remaining: 1)
            == .success([output[0]]))
    }

    @Test
    func validationBoundariesMatchLegacy() throws {
        #expect(try Self.copied(output: [0x61], length: 3, distance: 2, remaining: 3)
            == .distanceExceedsOutput)
        #expect(try Self.copied(output: [0x61], length: 3, distance: 0, remaining: 3)
            == .distanceExceedsOutput)
        #expect(try Self.copied(output: [0x61, 0x62], length: 4, distance: 2, remaining: 3)
            == .outputLimit)
        #expect(try Self.copied(output: [0x61, 0x62], length: 4, distance: 2, remaining: 4)
            == .success([0x61, 0x62, 0x61, 0x62]))
    }

    @Test
    func matchesLegacyAcrossDistanceLengthAndLimitMatrix() throws {
        for outputCount in [0, 1, 2, 5, 32] {
            let output = (0 ..< outputCount).map { UInt8(($0 * 37 + 11) & 0xFF) }
            for distance in 0 ... 8 {
                for length in [0, 1, 2, 3, 4, 5, 17, 64, 258] {
                    for remaining in [0, 1, 3, 4, 17, 64, 258] {
                        let actual = try Self.copied(
                            output: output,
                            length: length,
                            distance: distance,
                            remaining: remaining
                        )
                        let expected = Self.legacyCopied(
                            output: output,
                            length: length,
                            distance: distance,
                            remaining: remaining
                        )
                        #expect(
                            actual == expected,
                            Comment(rawValue: "outputCount=\(outputCount) length=\(length) distance=\(distance) remaining=\(remaining)")
                        )
                    }
                }
            }
        }
    }

    @Test
    func fixedHuffmanDistanceOneInflatesRepeatedByte() throws {
        // Literal 'A', length 3 at distance 1, end of block.
        let input: [UInt8] = [0x73, 0x04, 0x02, 0x00]
        #expect(try Inflater.inflate(input[...]) == [0x41, 0x41, 0x41, 0x41])
    }

    @Test
    func fixedHuffmanRejectsDistanceBeyondOutput() {
        // Literal 'A', length 3 at distance 2, end of block.
        let input: [UInt8] = [0x73, 0x04, 0x42, 0x00]
        #expect(throws: KlibFormatError.corruptDeflateStream("distance 2 exceeds output")) {
            try Inflater.inflate(input[...])
        }
    }

    @Test
    func fixedHuffmanRejectsCopyBeyondDeclaredRemainingSize() {
        let input: [UInt8] = [0x73, 0x04, 0x02, 0x00]
        do {
            _ = try Inflater.inflate(input[...], uncompressedSize: 3)
            Issue.record("expected inflate to throw")
        } catch KlibFormatError.sizeMismatch {
        } catch {
            Issue.record("expected sizeMismatch, got \(error)")
        }
    }

    @Test
    func zlibRunsUseOverlappingBackwardReferences() throws {
        let runOfA: [UInt8] = [0x4B, 0x4C, 0x1C, 0x05, 0xC4, 0x02, 0x00]
        #expect(try Inflater.inflate(runOfA[...]) == Array(repeating: 0x61, count: 300))

        let abcd: [UInt8] = [0x4B, 0x4C, 0x4A, 0x4E, 0x49, 0x1C, 0xC5, 0x83, 0x06, 0x03, 0x00]
        let expectedABCD = Array(String(repeating: "abcd", count: 100).utf8)
        #expect(try Inflater.inflate(abcd[...]) == expectedABCD)

        let xyzAndBytes: [UInt8] = [
            0xAB, 0xA8, 0xAC, 0xAA, 0x18, 0x45, 0xA3, 0x88, 0xDA, 0x88, 0x81, 0x91,
            0x89, 0x99, 0x85, 0x95, 0x8D, 0x9D, 0x83, 0x93, 0x8B, 0x9B, 0x87, 0x97,
            0x8F, 0x5F, 0x40, 0x50, 0x48, 0x58, 0x44, 0x54, 0x4C, 0x5C, 0x42, 0x52,
            0x4A, 0x5A, 0x46, 0x56, 0x4E, 0x1E, 0x00,
        ]
        let expectedXYZ = Array(String(repeating: "xyz", count: 200).utf8) + (0 ..< 32).map(UInt8.init)
        #expect(try Inflater.inflate(xyzAndBytes[...]) == expectedXYZ)
    }
}
