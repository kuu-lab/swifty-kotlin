@testable import CompilerCore
import Foundation
import Testing

extension CharacterLiteralRecoveryTests {
    @Test
    func borrowedSlicePreservesOrderedProblemsAndCursor() throws {
        let bytes = Data([0x78, 0x78, 0x20, 0x27, 0xFF, 0x0D, 0x0A]).dropFirst(2)
        let result = try #require(LeanParser.scanCharacterLiteral(bytes, at: 1))
        #expect(result.value == 0)
        #expect(result.tokenEnd == 3)
        #expect(result.cursor == 3)
        #expect(result.diagnostics.map(\.problem) == [.invalidUTF8, .unterminated])
        #expect(result.diagnostics.map(\.start) == [2, 1])
        #expect(result.diagnostics.map(\.end) == [3, 3])
        for index in [-1, 0, bytes.count, Int.max] {
            #expect(LeanParser.scanCharacterLiteral(bytes, at: index) == nil)
        }
        #expect(LeanParser.scanCharacterLiteral(Data(), at: 0) == nil)
    }

    @Test
    func incompleteEscapeKeepsTheRecoveryCursorBeforeTheTokenEnd() throws {
        let result = try #require(LeanParser.scanCharacterLiteral(Data([0x27, 0x5C]), at: 0))
        #expect(result.tokenEnd == 2)
        #expect(result.cursor == 1)
        #expect(result.diagnostics.map(\.problem) == [.incompleteEscape])
    }
}
