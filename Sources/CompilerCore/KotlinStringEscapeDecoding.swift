import Foundation

internal func normalizeKotlinRawStringLineEndings(_ value: String) -> String {
    LeanParser.normalizeRawStringLineEndings(value)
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
