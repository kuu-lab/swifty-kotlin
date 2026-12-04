import Foundation

extension LeanParser {
    enum CharacterLiteralProblem: UInt64 {
        case unterminated = 1
        case empty = 2
        case incompleteEscape = 3
        case invalidEscape = 4
        case invalidUnicode = 5
        case invalidUTF8 = 6
        case nonBMP = 7
        case surplus = 8
    }

    struct CharacterLiteralScan {
        let value: UInt32
        let tokenEnd: Int
        let cursor: Int
        let diagnostics: [(problem: CharacterLiteralProblem, start: Int, end: Int)]
    }

    private typealias ScanCharacterLiteral = @convention(c) (
        UnsafeRawPointer, Int, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let scanCharacterLiteralEntry = featureSymbol(
        "kswiftk_lean_parser_char_literal_scan", as: ScanCharacterLiteral.self
    )

    static func scanCharacterLiteral(_ bytes: Data, at start: Int) -> CharacterLiteralScan? {
        guard let scan = scanCharacterLiteralEntry, start >= 0, start < bytes.count else { return nil }
        return bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            // Three result words followed by up to two ordered (problem, start, end) triples.
            return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 9) { output in
                guard let result = output.baseAddress else { return nil }
                let written = scan(base, buffer.count, start, result, output.count)
                guard (3 ... 9).contains(written), written.isMultiple(of: 3),
                      let value = UInt16(exactly: result[0]),
                      result[2] > UInt64(start), result[2] <= result[1], result[1] <= UInt64(buffer.count)
                else { return nil }

                var diagnostics: [(CharacterLiteralProblem, Int, Int)] = []
                for index in stride(from: 3, to: Int(written), by: 3) {
                    guard let problem = CharacterLiteralProblem(rawValue: result[index]),
                          result[index + 1] >= UInt64(start),
                          result[index + 1] <= result[index + 2],
                          result[index + 2] <= UInt64(buffer.count)
                    else { return nil }
                    diagnostics.append((problem, Int(result[index + 1]), Int(result[index + 2])))
                }
                return CharacterLiteralScan(
                    value: UInt32(value), tokenEnd: Int(result[1]), cursor: Int(result[2]), diagnostics: diagnostics
                )
            }
        }
    }
}
