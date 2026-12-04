import Foundation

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
    LeanParser.decodeKotlinStringEscapes(raw)
}

/// Legacy annotation token reconstruction added quotes around every segment
/// and repeated multi-dollar prefixes on closing delimiters. Its raw form can
/// equal a canonical raw literal containing quotes, so provenance is required.
internal enum KotlinStringLiteralRepresentation {
    case canonical
    case legacyAnnotationTokens
}

internal func extractKotlinStringLiteralContent(
    _ value: String,
    representation: KotlinStringLiteralRepresentation = .canonical
) -> (content: String, isRaw: Bool)? {
    if representation == .legacyAnnotationTokens {
        return extractLegacyAnnotationStringLiteralContent(value)
    }

    let dollarPrefix = String(value.prefix { $0 == "$" })
    let rawPrefix = dollarPrefix + "\"\"\""
    if value.hasPrefix(rawPrefix) {
        guard value.count >= rawPrefix.count + 3, value.hasSuffix("\"\"\"") else { return nil }
        return (String(value.dropFirst(rawPrefix.count).dropLast(3)), true)
    }

    let remainder = value.dropFirst(dollarPrefix.count)
    guard let quote = remainder.first, quote == "\"" || quote == "'",
          remainder.count >= 2, remainder.last == quote else { return nil }
    return (String(remainder.dropFirst().dropLast()), false)
}

private func extractLegacyAnnotationStringLiteralContent(_ value: String) -> (content: String, isRaw: Bool)? {
    var index = value.startIndex
    var dollarCount = 0
    while index < value.endIndex, value[index] == "$" {
        dollarCount += 1
        value.formIndex(after: &index)
    }

    guard index < value.endIndex else { return nil }
    let quoteChar = value[index]
    guard quoteChar == "\"" || quoteChar == "'" else { return nil }

    let dollarPrefix = String(repeating: "$", count: dollarCount)

    // Historical tokenRawText wrapped each segment in extra quotes:
    // - Regular `$"abc"` becomes `$""abc"$"`.
    // - Raw `$$"""abc"""` becomes `$$""""abc"$$"""`.
    // - Empty raw `$$""""""` becomes `$$"""$$"""`.
    let rawPrefix = dollarPrefix + String(repeating: quoteChar, count: 4)
    let rawSuffix = String(quoteChar) + dollarPrefix + String(repeating: quoteChar, count: 3)
    let emptyRaw = dollarPrefix + String(repeating: quoteChar, count: 3) + dollarPrefix + String(repeating: quoteChar, count: 3)

    if value == emptyRaw {
        return ("", true)
    }
    if value.hasPrefix(rawPrefix), value.hasSuffix(rawSuffix) {
        let start = value.index(value.startIndex, offsetBy: rawPrefix.count)
        let end = value.index(value.endIndex, offsetBy: -rawSuffix.count)
        return (start <= end ? String(value[start..<end]) : "", true)
    }

    let regularPrefix = dollarPrefix + String(repeating: quoteChar, count: 2)
    let regularSuffix = String(quoteChar) + dollarPrefix + String(quoteChar)
    if value.hasPrefix(regularPrefix), value.hasSuffix(regularSuffix) {
        let start = value.index(value.startIndex, offsetBy: regularPrefix.count)
        let end = value.index(value.endIndex, offsetBy: -regularSuffix.count)
        return (start <= end ? String(value[start..<end]) : "", false)
    }

    // Empty multi-dollar regular strings (`$$""`) are reconstructed as
    // `$$"$$"`, which must not fall through to the single-quote fallback.
    let emptyRegular = dollarPrefix + String(quoteChar) + dollarPrefix + String(quoteChar)
    if value == emptyRegular {
        return ("", false)
    }

    // Synthetic stub metadata already used a single delimiter pair even
    // when source-derived annotation arguments were double-wrapped.
    let singlePrefix = dollarPrefix + String(quoteChar)
    if value.count > singlePrefix.count,
       value.hasPrefix(singlePrefix),
       value.hasSuffix(String(quoteChar))
    {
        let start = value.index(value.startIndex, offsetBy: singlePrefix.count)
        let end = value.index(before: value.endIndex)
        return (start <= end ? String(value[start..<end]) : "", false)
    }

    return nil
}
