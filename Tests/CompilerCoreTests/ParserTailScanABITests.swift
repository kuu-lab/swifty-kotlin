@testable import CompilerCore
import Testing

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
