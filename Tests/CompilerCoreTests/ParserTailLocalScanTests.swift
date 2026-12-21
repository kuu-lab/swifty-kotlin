@testable import CompilerCore
import Testing

@Suite
struct ParserTailLocalScanTests {
    @Test func onlyPurelyLocalPreAndPostActionsAreCommitted() throws {
        let binding = try #require(TailLocalScanScalar(resolve: LeanParser.resolveFeatureSymbol))
        let top: UInt64 = 1 << 16
        let newline: UInt64 = 1 << 10

        func scan(token: UInt64 = 0, next: UInt64 = 0, state: UInt64 = 1 << 16,
                  boundary: LeanParser.TokenCode = .other, previous: LeanParser.TokenCode = .other,
                  label: Bool = false, nextAt: Bool = false, field: Bool = false) throws -> TailLocalScanResult
        {
            try #require(binding.call(.init(
                tokenBits: token, nextTokenBits: next, stateBits: state,
                boundaryKind: UInt8(boundary.rawValue), previousKind: UInt8(previous.rawValue),
                identifierLike: label, nextAt: nextAt, fieldKeyword: field
            )))
        }

        let ordinary = try scan(state: top | 1)
        #expect(ordinary.action == .consumeToken)
        #expect(ordinary.postAction == .continue)
        let semicolon = try scan(token: 1 << 8, next: newline)
        #expect(semicolon.postAction == .break)
        #expect(try scan(next: newline).postAction == nil)
        #expect(try scan(token: 1).action == nil) // Annotation needs genuine-declaration lookahead.
        #expect(try scan(token: 1 << 7, state: top | (1 << 3) | (1 << 10)).action == nil) // Delegate tracker.

        let boundary = try scan(token: newline, boundary: .funKeyword)
        #expect(boundary.stops)
        #expect(boundary.action == nil)
        let label = try scan(token: newline, boundary: .modifier, label: true, nextAt: true)
        #expect(!label.stops)
        #expect(label.action == .consumeToken)

        let backing = try scan(next: 1 << 1, state: top | (1 << 6) | (1 << 17), field: true)
        #expect(backing.backingField)
        #expect(backing.action == .break)
        let type = try scan(token: 1 << 3, state: top | (1 << 8), previous: .colon)
        #expect(type.canStartTypeName)
        #expect(type.action == .consumeToken)
    }
}
