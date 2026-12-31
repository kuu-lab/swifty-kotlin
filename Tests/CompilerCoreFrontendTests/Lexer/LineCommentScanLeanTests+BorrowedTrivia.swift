@testable import CompilerCore
import Foundation
import Testing

extension LineCommentScanLeanTests {
    @Test
    func borrowedTriviaDistinguishesStationaryResultsFromConsumedBytes() throws {
        let data = Data("x#!a\r\n  \t\t//é\n/*".utf8).dropFirst()
        let cases: [(Int, LeanParser.TriviaKind, Int)] = [
            (0, .shebang, 3), (1, .stop, 1), (3, .newline, 5),
            (5, .spaces, 7), (7, .tabs, 9), (9, .lineComment, 13),
            (13, .newline, 14), (14, .blockComment, 14), (16, .stop, 16),
        ]
        for (start, kind, end) in cases {
            let result = try #require(LeanParser.scanTrivia(data, at: start))
            #expect(result.kind == kind)
            #expect(result.end == end)
        }
        #expect(LeanParser.scanTrivia(data, at: -1) == nil)
        #expect(LeanParser.scanTrivia(data, at: data.count + 1) == nil)
        let empty = try #require(LeanParser.scanTrivia(Data(), at: 0))
        #expect(empty.kind == .stop)
        #expect(empty.end == 0)
    }
}
