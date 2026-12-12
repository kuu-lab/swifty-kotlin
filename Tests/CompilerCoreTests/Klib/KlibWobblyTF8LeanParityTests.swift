@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing

@Suite
struct KlibWobblyTF8LeanParityTests {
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
