import Foundation

extension LeanParser {
    private static let rawStringQuoteBodyLengthEntry = featureSymbol("kswiftk_lean_parser_raw_string_quote_body_length", as: RawStringQuoteBodyLength.self)

    private typealias RawStringQuoteBodyLength = @convention(c) (UInt64) -> UInt64

    static func rawStringQuoteBodyLength(_ length: Int) -> Int? {
        guard let rawStringQuoteBodyLengthCall = rawStringQuoteBodyLengthEntry else { return nil }
        return Int(exactly: rawStringQuoteBodyLengthCall(UInt64(length)))
    }
}
