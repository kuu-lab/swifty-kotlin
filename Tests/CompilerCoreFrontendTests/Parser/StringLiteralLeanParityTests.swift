#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StringLiteralLeanParityTests {
    @Test
    func unterminatedInterpolationStopsAtEndOfInput() throws {
        let lexed = lex("\"${value}\"")
        var tokens = Array(lexed.tokens.dropLast())
        let endMarker = try #require(tokens.firstIndex { $0.kind == .templateExprEnd })
        tokens.remove(at: endMarker)
        let slice = tokens[...]
        let opening = try #require(slice.first)

        let scan = try #require(
            LeanParser.scanStringLiteral(in: slice, from: slice.startIndex + 1, opening: opening.kind)
        )
        #expect(scan.stop == .unterminatedInterpolation)
        #expect(scan.endIndex == slice.endIndex)
    }
}
#endif
