@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing

@Suite
struct KlibWobblyTF8LeanParityTests {
    private enum Outcome: Equatable {
        case success([UInt16])
        case failure(KlibFormatError)
    }

    private enum LegacyKlibWobblyTF8 {
        static func codeUnits(_ bytes: ArraySlice<UInt8>) throws -> [UInt16] {
            var units: [UInt16] = []
            units.reserveCapacity(bytes.count)
            var index = bytes.startIndex
            while index < bytes.endIndex {
                let first = bytes[index]
                index += 1
                if first < 0x80 {
                    units.append(UInt16(first))
                    continue
                }
                let count: Int
                var scalar: UInt32
                let minimum: UInt32
                switch first {
                case 0xC2 ... 0xDF: (count, scalar, minimum) = (1, UInt32(first & 0x1F), 0x80)
                case 0xE0 ... 0xEF: (count, scalar, minimum) = (2, UInt32(first & 0x0F), 0x800)
                case 0xF0 ... 0xF4: (count, scalar, minimum) = (3, UInt32(first & 0x07), 0x10000)
                default: throw KlibFormatError.corruptChunk("invalid WobblyTF8 leading byte")
                }
                guard count <= bytes.endIndex - index else {
                    throw KlibFormatError.corruptChunk("truncated WobblyTF8 string")
                }
                for _ in 0 ..< count {
                    let byte = bytes[index]
                    index += 1
                    guard byte & 0xC0 == 0x80 else {
                        throw KlibFormatError.corruptChunk("invalid WobblyTF8 continuation byte")
                    }
                    scalar = (scalar << 6) | UInt32(byte & 0x3F)
                }
                guard scalar >= minimum, scalar <= 0x10FFFF else {
                    throw KlibFormatError.corruptChunk("invalid WobblyTF8 code point")
                }
                if scalar <= 0xFFFF {
                    units.append(UInt16(scalar))
                } else {
                    let offset = scalar - 0x10000
                    units.append(UInt16(0xD800 + (offset >> 10)))
                    units.append(UInt16(0xDC00 + (offset & 0x3FF)))
                }
            }
            return units
        }
    }

    private func productOutcome(_ bytes: [UInt8]) -> Outcome {
        do {
            return .success(try KlibStringEncoding.codeUnits(bytes[...]))
        } catch let error as KlibFormatError {
            return .failure(error)
        } catch {
            Issue.record("unexpected error: \(error)")
            return .failure(.corruptChunk("unexpected"))
        }
    }

    private func legacyOutcome(_ bytes: [UInt8]) -> Outcome {
        do {
            return .success(try LegacyKlibWobblyTF8.codeUnits(bytes[...]))
        } catch let error as KlibFormatError {
            return .failure(error)
        } catch {
            Issue.record("unexpected legacy error: \(error)")
            return .failure(.corruptChunk("unexpected"))
        }
    }

    private func encodedWobblyScalar(_ scalar: UInt32) -> [UInt8] {
        if scalar < 0x80 {
            return [UInt8(scalar)]
        } else if scalar < 0x800 {
            return [UInt8(0xC0 + scalar / 0x40), UInt8(0x80 + scalar % 0x40)]
        } else if scalar < 0x10000 {
            return [
                UInt8(0xE0 + scalar / 0x1000),
                UInt8(0x80 + (scalar / 0x40) % 0x40),
                UInt8(0x80 + scalar % 0x40),
            ]
        }
        return [
            UInt8(0xF0 + scalar / 0x40000),
            UInt8(0x80 + (scalar / 0x1000) % 0x40),
            UInt8(0x80 + (scalar / 0x40) % 0x40),
            UInt8(0x80 + scalar % 0x40),
        ]
    }

    @Test
    func matchesLegacyAcrossScalarAndMalformedBoundaries() {
        let scalars: [UInt32] = [
            0, 1, 0x7F, 0x80, 0x7FF, 0x800,
            0xD7FF, 0xD800, 0xDBFF, 0xDC00, 0xDFFF, 0xE000, 0xFFFF,
            0x10000, 0x10001, 0x1F600, 0x10FFFF,
        ]
        var cases = scalars.map(encodedWobblyScalar)
        cases.append(scalars.flatMap(encodedWobblyScalar))
        cases.append(contentsOf: [
            [],
            [0x80], [0xBF], [0xC0, 0x80], [0xC1, 0xBF], [0xF5, 0x80, 0x80, 0x80], [0xFF],
            [0xC2], [0xE0], [0xE0, 0x80], [0xF0], [0xF0, 0x80], [0xF0, 0x80, 0x80],
            [0xE2, 0x41], [0xE2, 0x41, 0xAC], [0xF0, 0x9F, 0x41, 0x80],
            [0xC0, 0xAF], [0xE0, 0x80, 0xAF], [0xF0, 0x80, 0x80, 0xAF],
            [0xF4, 0x90, 0x80, 0x80],
            [0x41, 0xED, 0xA0, 0x80, 0x42],
        ])
        for bytes in cases {
            #expect(productOutcome(bytes) == legacyOutcome(bytes), Comment(rawValue: bytes.map { String(format: "%02X", $0) }.joined(separator: " ")))
        }
    }

    @Test
    func validSupplementaryScalarsProduceSurrogatePairs() throws {
        for scalar in [UInt32(0x10000), 0x10001, 0x1F600, 0x10FFFF] {
            let units = try KlibStringEncoding.codeUnits(encodedWobblyScalar(scalar)[...])
            let offset = scalar - 0x10000
            #expect(units == [UInt16(0xD800 + offset / 0x400), UInt16(0xDC00 + offset % 0x400)])
        }
    }

    @Test
    func isolatedSurrogatesRoundTripToOriginalUnits() throws {
        for (bytes, unit) in [([UInt8(0xED), 0xA0, 0x80], UInt16(0xD800)), ([UInt8(0xED), 0xBF, 0xBF], UInt16(0xDFFF))] {
            let literal = try KlibStringEncoding.literal(bytes[...])
            #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(literal) == [unit])
        }
    }
}
