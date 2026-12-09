import Foundation

extension LeanParser {
    static func rawStringQuoteBodyLength(_ length: Int) -> Int? {
        guard let result = runWordBatch([RawStringQuoteRunInput(length: UInt64(length))])?.first else { return nil }
        return Int(exactly: result.bodyEnd)
    }
}
