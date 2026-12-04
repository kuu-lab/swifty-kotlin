import Foundation
import RuntimeABI

private let simpleKotlinStringEscapes: [Character: Character] = [
    "n": "\n",
    "t": "\t",
    "r": "\r",
    "\"": "\"",
    "'": "'",
    "\\": "\\",
    "$": "$",
    "b": "\u{08}",
]

/// Kotlin normalizes CR and CRLF line endings to LF inside raw string literals
/// at compile time, regardless of the platform the compiler runs on.
/// Iterates Unicode scalars because Swift treats CRLF as a single grapheme cluster.
internal func normalizeKotlinRawStringLineEndings(_ value: String) -> String {
    guard value.contains("\r") else { return value }
    var result = String.UnicodeScalarView()
    var index = value.unicodeScalars.startIndex
    let end = value.unicodeScalars.endIndex
    while index < end {
        let scalar = value.unicodeScalars[index]
        if scalar == "\r" {
            result.append("\n")
            let next = value.unicodeScalars.index(after: index)
            if next < end, value.unicodeScalars[next] == "\n" {
                index = value.unicodeScalars.index(after: next)
            } else {
                index = next
            }
        } else {
            result.append(scalar)
            index = value.unicodeScalars.index(after: index)
        }
    }
    return String(result)
}

internal func decodeKotlinStringEscapes(_ raw: String) -> String {
    var result = ""
    var index = raw.startIndex

    func advance(_ current: String.Index, by offset: Int) -> String.Index {
        raw.index(current, offsetBy: offset, limitedBy: raw.endIndex) ?? raw.endIndex
    }

    while index < raw.endIndex {
        let character = raw[index]
        guard character == "\\" else {
            result.append(contentsOf: KotlinStringSurrogateEncoding.encode(String(character)))
            index = raw.index(after: index)
            continue
        }

        let escapeIndex = raw.index(after: index)
        guard escapeIndex < raw.endIndex else {
            result.append("\\")
            break
        }

        let escape = raw[escapeIndex]
        if let decoded = simpleKotlinStringEscapes[escape] {
            result.append(decoded)
            index = raw.index(after: escapeIndex)
            continue
        }
        switch escape {
        case "u":
            let hexStart = raw.index(after: escapeIndex)
            let hexEnd = advance(hexStart, by: 4)
            let hexDigits = String(raw[hexStart..<hexEnd])
            if hexDigits.count == 4,
               let scalarValue = UInt32(hexDigits, radix: 16)
            {
                if (0xD800 ... 0xDBFF).contains(scalarValue),
                   hexEnd < raw.endIndex,
                   raw[hexEnd] == "\\"
                {
                    let nextEscapeIndex = raw.index(after: hexEnd)
                    if nextEscapeIndex < raw.endIndex,
                       raw[nextEscapeIndex] == "u"
                    {
                        let lowStart = raw.index(after: nextEscapeIndex)
                        let lowEnd = advance(lowStart, by: 4)
                        let lowDigits = String(raw[lowStart..<lowEnd])
                        if lowDigits.count == 4,
                           let lowValue = UInt32(lowDigits, radix: 16),
                           (0xDC00 ... 0xDFFF).contains(lowValue)
                        {
                            let highTenBits = scalarValue - 0xD800
                            let lowTenBits = lowValue - 0xDC00
                            let combined = 0x10000 + (highTenBits << 10) + lowTenBits
                            if let scalar = UnicodeScalar(combined) {
                                result.unicodeScalars.append(scalar)
                                index = lowEnd
                                continue
                            }
                        }
                    }
                }

                if let scalar = UnicodeScalar(scalarValue) {
                    result.append(contentsOf: KotlinStringSurrogateEncoding.encode(String(scalar)))
                    index = hexEnd
                } else if KotlinStringSurrogateEncoding.markerValue(for: scalarValue) != nil {
                    result.append(contentsOf: KotlinStringSurrogateEncoding.fromUTF16CodeUnits([UInt16(scalarValue)]))
                    index = hexEnd
                } else {
                    result.append("\\")
                    result.append("u")
                    index = raw.index(after: escapeIndex)
                }
            } else {
                result.append("\\")
                result.append("u")
                index = raw.index(after: escapeIndex)
            }
        default:
            result.append(contentsOf: KotlinStringSurrogateEncoding.encode(String(escape)))
            index = raw.index(after: escapeIndex)
        }
    }

    return result
}

/// Legacy annotation token reconstruction added quotes around every segment
/// and repeated multi-dollar prefixes on closing delimiters. Its raw form can
/// equal a canonical raw literal containing quotes, so provenance is required.
internal enum KotlinStringLiteralRepresentation {
    case canonical
    case legacyAnnotationTokens
}

/// Strips exactly one delimiter pair from an annotation string literal using
/// the verified Lean plan. Every delimiter byte is ASCII, so the Lean byte
/// offsets land on character boundaries even when the content is multi-byte.
internal func extractKotlinStringLiteralContent(
    _ value: String,
    representation: KotlinStringLiteralRepresentation = .canonical
) -> (content: String, isRaw: Bool)? {
    let bytes = Array(value.utf8)
    guard let plan = LeanParser.annotationStringLiteral(
        bytes: bytes, legacy: representation == .legacyAnnotationTokens
    ) else {
        preconditionFailure("Lean annotation string literal scanner is unavailable")
    }
    guard let extraction = plan else { return nil }
    let content = String(decoding: bytes[extraction.start ..< extraction.stop], as: UTF8.self)
    return (content, extraction.isRaw)
}
