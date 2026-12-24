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

@Suite
struct ParserTailScanABITests {
    @Test func everyActionKeepsItsOriginalWireCode() {
        let top: UInt64 = 1 << 16
        let stopsAtFunctionDelegation: UInt64 = 1 << 8
        let annotationComplete: UInt64 = 1 << 23
        let vectors: [(TailScanInput, UInt8)] = [
            (.init(mode: 2, tokenBits: 0, nextTokenBits: 0, stateBits: 1 << 15, oracleBits: 0), 0), // Progress
            (.init(mode: 1, tokenBits: 1 << 8, nextTokenBits: 0, stateBits: top, oracleBits: 0), 1), // Semicolon
            (.init(mode: 0, tokenBits: 1 << 3, nextTokenBits: 0,
                   stateBits: top | stopsAtFunctionDelegation, oracleBits: 0), 2), // Unexpected by
            (.init(mode: 0, tokenBits: 1, nextTokenBits: 0,
                   stateBits: top | stopsAtFunctionDelegation | annotationComplete | (1 << 21), oracleBits: 0), 3),
            (.init(mode: 0, tokenBits: 1, nextTokenBits: 0, stateBits: top | annotationComplete, oracleBits: 0), 4),
            (.init(mode: 0, tokenBits: 1 << 7, nextTokenBits: 0,
                   stateBits: top | (1 << 3) | (1 << 10), oracleBits: 1 << 8), 5), // Delegate brace
            (.init(mode: 0, tokenBits: 1 << 7, nextTokenBits: 0, stateBits: top | 1, oracleBits: 0), 6),
            (.init(mode: 0, tokenBits: 1 << 7, nextTokenBits: 0, stateBits: top, oracleBits: 0), 7),
            (.init(mode: 0, tokenBits: 0, nextTokenBits: 0, stateBits: top, oracleBits: 0), 8),
            (.init(mode: 1, tokenBits: 0, nextTokenBits: 0, stateBits: top, oracleBits: 0), 9),
            (.init(mode: 0, tokenBits: 1 << 5, nextTokenBits: 1 << 6,
                   stateBits: top | stopsAtFunctionDelegation, oracleBits: 0), 10), // Companion object
            (.init(mode: 2, tokenBits: 0, nextTokenBits: 0, stateBits: 0, oracleBits: 0), 11), // Recovery
        ]
        for (input, expected) in vectors {
            #expect(LeanParser.tailScanDecision(input)?.rawValue == expected)
        }
    }
}

extension ParserTailScanABITests {
    private func word(_ bits: [Int]) -> UInt64 {
        bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) }
    }

    private func decision(
        mode: UInt64,
        token: [Int] = [],
        next: [Int] = [],
        state: [Int] = [],
        oracle: [Int] = []
    ) -> UInt8? {
        LeanParser.tailScanDecision(TailScanInput(
            mode: mode,
            tokenBits: word(token),
            nextTokenBits: word(next),
            stateBits: word(state),
            oracleBits: word(oracle)
        ))?.rawValue
    }

    @Test
    func bridgePreConsumptionActions() throws {
        #expect(try #require(decision(mode: 0, state: [6, 16, 17], oracle: [0])) == 1)
        #expect(try #require(decision(mode: 0, token: [0], state: [8, 16, 21, 23])) == 3)
        #expect(try #require(decision(mode: 0, token: [5], next: [6], state: [8, 16])) == 10)
        #expect(try #require(decision(mode: 0, token: [3], state: [8, 16])) == 2)
        #expect(try #require(decision(mode: 0, state: [16], oracle: [4, 6])) == 1)
        #expect(try #require(decision(mode: 0, token: [0], state: [16, 23])) == 4)
        #expect(try #require(decision(mode: 0, token: [7], state: [3, 10, 16], oracle: [8])) == 5)
        #expect(try #require(decision(mode: 0, token: [7], state: [0, 16])) == 6)
        #expect(try #require(decision(mode: 0, token: [7], state: [16])) == 7)
        #expect(try #require(decision(mode: 0)) == 8)
    }

    @Test
    func bridgePostConsumptionNewlineActions() throws {
        #expect(try #require(decision(mode: 1, token: [8], state: [16])) == 1)
        #expect(try #require(decision(mode: 1, next: [10], state: [24])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [9])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [7, 9])) == 1)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [10])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [11, 12])) == 9)
        #expect(try #require(decision(mode: 1, next: [10])) == 1)
    }

    @Test
    func bridgeDeclaredTypeColonAfterBy() throws {
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7, 11])) == 1)
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7, 11, 20])) == 9)
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7])) == 9)
    }

    @Test
    func bridgeFinalProgressFallback() throws {
        #expect(try #require(decision(mode: 2)) == 11)
        #expect(try #require(decision(mode: 2, state: [15])) == 0)
        #expect(try #require(decision(mode: 2, oracle: [4])) == 0)
    }
}
