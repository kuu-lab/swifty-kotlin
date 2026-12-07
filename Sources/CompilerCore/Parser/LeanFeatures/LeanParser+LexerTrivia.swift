import Foundation

extension LeanParser {
    private typealias TriviaScan = @convention(c) (UnsafePointer<UInt8>?, Int, Int) -> UInt64

    private static let triviaScan = featureSymbol("kswiftk_lean_parser_lexer_trivia", as: TriviaScan.self)

    enum TriviaKind: UInt8 {
        case stop = 0
        case spaces = 1
        case tabs = 2
        case newline = 3
        case shebang = 4
        case lineComment = 5
        case blockComment = 6
    }

    static func scanTrivia(_ source: Data, at start: Int) -> (kind: TriviaKind, end: Int)? {
        guard let triviaScan, start >= 0, start <= source.count else { return nil }
        let encoded = source.withUnsafeBytes {
            triviaScan($0.bindMemory(to: UInt8.self).baseAddress, $0.count, start)
        }
        guard let kind = TriviaKind(rawValue: UInt8(encoded & 7)) else { return nil }
        let end = Int(encoded >> 3)
        switch kind {
        case .stop, .blockComment:
            guard end == start else { return nil }
        default:
            guard start < end, end <= source.count else { return nil }
        }
        return (kind, end)
    }
}
