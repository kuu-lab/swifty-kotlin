@testable import CompilerCore
import Foundation
import Testing

@Suite
struct InflateOverlapCopyLeanParityTests {
    private static func legacyCopy(
        length: Int,
        distance: Int,
        outputLimit: Int,
        output: [UInt8]
    ) -> Result<[UInt8], LeanParser.KlibOverlapCopyResult> {
        guard distance <= output.count, distance > 0 else {
            return .failure(LeanParser.KlibOverlapCopyResult.distanceExceedsOutput)
        }
        guard length <= outputLimit - output.count else {
            return .failure(LeanParser.KlibOverlapCopyResult.outputLimitExceeded)
        }
        var dynamic = output
        var appended: [UInt8] = []
        for _ in 0 ..< length {
            let byte = dynamic[dynamic.count - distance]
            appended.append(byte)
            dynamic.append(byte)
        }
        return .success(appended)
    }

    private static func leanCopy(
        length: Int,
        distance: Int,
        outputLimit: Int,
        output: [UInt8]
    ) -> Result<[UInt8], LeanParser.KlibOverlapCopyResult> {
        switch LeanParser.klibOverlapCopy(
            length: length,
            distance: distance,
            outputLimit: outputLimit,
            output: output
        ) {
        case .success(let appended): return .success(appended)
        case .distanceExceedsOutput: return .failure(LeanParser.KlibOverlapCopyResult.distanceExceedsOutput)
        case .outputLimitExceeded: return .failure(LeanParser.KlibOverlapCopyResult.outputLimitExceeded)
        }
    }

    @Test
    func distanceOneAndOverlappingCopiesMatchLegacy() throws {
        let repeated = try Self.leanCopy(length: 12, distance: 1, outputLimit: 20, output: [0x41]).get()
        #expect(repeated == Array(repeating: 0x41, count: 12))

        let overlapping = try Self.leanCopy(length: 9, distance: 2, outputLimit: 20, output: [0x41, 0x42]).get()
        #expect(overlapping == [0x41, 0x42, 0x41, 0x42, 0x41, 0x42, 0x41, 0x42, 0x41])
    }

    @Test
    func matchesLegacyAcrossOverlapAndBoundaryMatrix() {
        var state: UInt64 = 0x9E3779B97F4A7C15
        func nextByte() -> UInt8 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return UInt8((state >> 32) & 0xFF)
        }
        func nextInt(_ upperBound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 32) % UInt64(upperBound))
        }

        for _ in 0 ..< 240 {
            let outputCount = nextInt(40)
            let output = (0 ..< outputCount).map { _ in nextByte() }
            let length = nextInt(260)
            let distance = nextInt(45)
            let slack = nextInt(270)
            let outputLimit = outputCount + slack
            let expected = Self.legacyCopy(
                length: length,
                distance: distance,
                outputLimit: outputLimit,
                output: output
            )
            let actual = Self.leanCopy(
                length: length,
                distance: distance,
                outputLimit: outputLimit,
                output: output
            )
            #expect(actual == expected)
        }
    }

    @Test
    func distanceAndRemainingFailuresMatchLegacy() {
        let shortOutput: [UInt8] = [0x41, 0x42]
        #expect(Self.leanCopy(length: 3, distance: 3, outputLimit: 20, output: shortOutput) == .failure(LeanParser.KlibOverlapCopyResult.distanceExceedsOutput))
        #expect(Self.leanCopy(length: 3, distance: 0, outputLimit: 20, output: shortOutput) == .failure(LeanParser.KlibOverlapCopyResult.distanceExceedsOutput))
        #expect(Self.leanCopy(length: 4, distance: 2, outputLimit: 5, output: shortOutput) == .failure(LeanParser.KlibOverlapCopyResult.outputLimitExceeded))
        #expect(Self.leanCopy(length: 3, distance: 2, outputLimit: 5, output: shortOutput) == .success([0x41, 0x42, 0x41]))
    }

    @Test
    func ffiTransferRemainsBoundedForLargeOutput() throws {
        let output = (0 ..< 65_536).map { UInt8($0 & 0xFF) }
        let started = Date()
        for _ in 0 ..< 20 {
            let appended = try Self.leanCopy(length: 258, distance: 32_768, outputLimit: output.count + 258, output: output).get()
            #expect(appended.count == 258)
        }
        #expect(Date().timeIntervalSince(started) < 2.0)
    }

    @Test
    func existingDynamicAndLongRunBlocksStillInflate() throws {
        let dynamicCompressed: [UInt8] = [
            0x05, 0xC1, 0x01, 0x01, 0x00, 0x00, 0x08, 0xC3, 0xA0, 0xAC, 0xEC, 0xF6, 0xCF, 0x20,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x55,
            0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x6D, 0xDB, 0xB6,
            0x6D, 0xDB, 0xB6, 0x6D, 0xDB, 0xB6, 0xED, 0xEE, 0xEE, 0x01,
        ]
        let dynamicOutput = try Inflater.inflate(dynamicCompressed[...])
        #expect(dynamicOutput.count == 179)
        #expect(dynamicOutput.prefix(100).allSatisfy { $0 == UInt8(ascii: "a") })

        let longRunCompressed: [UInt8] = [
            0x4B, 0x4C, 0xC4, 0x07, 0x18, 0x18, 0x99, 0x98, 0x59, 0x58, 0xD9, 0xD8, 0x39, 0x38,
            0xB9, 0xB8, 0x79, 0x78, 0xF9, 0xF8, 0x05, 0x04, 0x85, 0x84, 0x45, 0x44, 0xC5, 0xC4,
            0x25, 0x24, 0xA5, 0xA4, 0x65, 0x64, 0xE5, 0xE4, 0x2B, 0x2A, 0xAB, 0xC8, 0x46, 0x00,
        ]
        let longRunOutput = try Inflater.inflate(longRunCompressed[...])
        #expect(longRunOutput.count == 122)
    }
}
