import Foundation

extension LeanParser {
    private typealias SkipTemplateQuotedLiteral = @convention(c) (UnsafeRawPointer, Int, Int) -> UInt

    private static let skipTemplateQuotedLiteral = featureSymbol(
        "kswiftk_lean_parser_skip_template_quoted_literal", as: SkipTemplateQuotedLiteral.self
    )

    static func skippedTemplateQuotedLiteralEnd(in bytes: Data, at start: Int) -> Int? {
        guard let skipTemplateQuotedLiteral, start >= 0, start < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            let end = skipTemplateQuotedLiteral(base, buffer.count, start)
            guard end > UInt(start), end <= UInt(buffer.count) else { return nil }
            return Int(end)
        }
    }
}
