@testable import CompilerCore
import Foundation
import Testing

@Suite
struct MetadataConstValueCoderTests {
    @Test
    func scalarBoundariesAndFloatBitsMatchLegacyEncoding() throws {
        let interner = StringInterner()
        let scalars: [KIRExprKind] = [
            .intLiteral(.min), .intLiteral(.max), .longLiteral(.min), .longLiteral(.max),
            .uintLiteral(.min), .uintLiteral(.max), .ulongLiteral(.min), .ulongLiteral(.max),
            .charLiteral(.min), .charLiteral(.max), .boolLiteral(false), .boolLiteral(true),
        ]
        let patterns: [UInt64] = [
            0, 0x8000_0000_0000_0000, 0x7FF8_0000_0000_0001, 0xFFF0_0000_0000_1234, .max,
        ]
        let floats = patterns.flatMap { bits -> [KIRExprKind] in
            [.floatLiteral(Double(bitPattern: bits)), .doubleLiteral(Double(bitPattern: bits))]
        }
        for literal in scalars + floats {
            let expected = try #require(legacyEncoding(literal, interner: interner))
            let encoded = try #require(MetadataConstValueCoder.encode(literal, resolver: interner.resolve))
            #expect(encoded == expected)
            let decoded = try #require(MetadataConstValueCoder.decode(encoded, interner: interner.intern))
            #expect(legacyEncoding(decoded, interner: interner) == expected)
        }
        #expect(MetadataConstValueCoder.encode(.unit, resolver: interner.resolve) == nil)
    }

    @Test
    func utf8ValuesRoundTripByteForByteBeforeInterning() throws {
        let texts = [
            "", "a", "ab", "abc", "abcd", "日本語 🐈", "e\u{301}", "x\0y", "end\u{FEFF}",
            String(repeating: "日本語\0x", count: 4096), "\u{FEFF}", "\u{FEFF}\u{FEFF}日本語",
        ]
        for text in texts {
            let interner = StringInterner()
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let encoded = try #require(MetadataConstValueCoder.encode(literal, resolver: interner.resolve))
            let legacyText = text.utf8.starts(with: [0xEF, 0xBB, 0xBF]) ? "\u{FEFF}" + text : text
            #expect(encoded == "s:" + Data(legacyText.utf8).base64EncodedString())
            var received: [UInt8]?
            let decoded = MetadataConstValueCoder.decode(encoded) { decodedText in
                received = Array(decodedText.utf8)
                return interner.intern(decodedText)
            }
            #expect(decoded == literal)
            #expect(received == Array(text.utf8))
        }
    }

    @Test
    func acceptedLegacyPayloadsAndFailuresMatch() {
        let interner = StringInterner()
        let samples = [
            "", "i", "z:1", "ulx:1", ":s", "b:0", "b:1", "b:", "b:2", "b:01", "b:+1", "b:false", "b:1\0",
            "s:", "s:====", "s:AAAA====", "s:AA=A", "s:AB==", "s:AAB=", "s:AA==AAAA", "s:AA=", "s:A===",
            "s:ABCD\n", "s:😀", "s:_w==", "s:/w==", "s:wIA=", "s:7aCA", "s:77u/", "s:77u/QQ==", "s:77u/77u/",
        ]
        let numbers = [
            "", "+", "-", "-0", "+0", "-000", "001", "+001", "-001", " 1", "1\n", "1:2", "1\0", "８",
            "9223372036854775807", "-9223372036854775808", "9223372036854775808", "-9223372036854775809",
            "18446744073709551615", "18446744073709551616", "4294967295", "4294967296",
            String(repeating: "0", count: 4096) + "1",
        ]
        let wireValues = samples + ["i", "l", "u", "ul", "c", "f", "d"].flatMap { tag in
            numbers.map { "\(tag):\($0)" }
        }
        for encoded in wireValues {
            let expected = legacyDecoding(encoded, interner: interner)
            let actual = MetadataConstValueCoder.decode(encoded, interner: interner.intern)
            #expect(
                actual.flatMap { legacyEncoding($0, interner: interner) } ==
                    expected.flatMap { legacyEncoding($0, interner: interner) },
                "\(encoded)"
            )
        }
    }

    private func legacyEncoding(_ kind: KIRExprKind, interner: StringInterner) -> String? {
        switch kind {
        case let .intLiteral(value): "i:\(value)"
        case let .longLiteral(value): "l:\(value)"
        case let .uintLiteral(value): "u:\(value)"
        case let .ulongLiteral(value): "ul:\(value)"
        case let .floatLiteral(value): "f:\(value.bitPattern)"
        case let .doubleLiteral(value): "d:\(value.bitPattern)"
        case let .charLiteral(value): "c:\(value)"
        case let .boolLiteral(value): "b:\(value ? 1 : 0)"
        case let .stringLiteral(value): "s:\(Data(interner.resolve(value).utf8).base64EncodedString())"
        default: nil
        }
    }

    private func legacyDecoding(_ encoded: String, interner: StringInterner) -> KIRExprKind? {
        guard let separator = encoded.firstIndex(of: ":") else { return nil }
        let tag = String(encoded[..<separator])
        let payload = String(encoded[encoded.index(after: separator)...])
        switch tag {
        case "i": return Int64(payload).map { .intLiteral($0) }
        case "l": return Int64(payload).map { .longLiteral($0) }
        case "u": return UInt64(payload).map { .uintLiteral($0) }
        case "ul": return UInt64(payload).map { .ulongLiteral($0) }
        case "f": return UInt64(payload).map { .floatLiteral(Double(bitPattern: $0)) }
        case "d": return UInt64(payload).map { .doubleLiteral(Double(bitPattern: $0)) }
        case "c": return UInt32(payload).map { .charLiteral($0) }
        case "b":
            guard payload == "0" || payload == "1" else { return nil }
            return .boolLiteral(payload == "1")
        case "s":
            guard let data = Data(base64Encoded: payload),
                  let text = String(data: data, encoding: .utf8)
            else { return nil }
            return .stringLiteral(interner.intern(text))
        default: return nil
        }
    }
}
