@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct TailScanLeanTests {
    private func word(_ bits: [Int]) -> UInt64 {
        bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) }
    }

    private func decision(
        mode: UInt64,
        token: [Int] = [],
        next: [Int] = [],
        state: [Int] = [],
        oracle: [Int] = []
    ) -> UInt64? {
        LeanParser.tailScanDecision([mode, word(token), word(next), word(state), word(oracle)])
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

    @Test
    func testDeclaredTypeMayContinueOnNextLine() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun value()
            : Int = 1
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testDelegateObjectBraceRemainsInPropertyInitializer() throws {
        let (_, ctx) = try buildASTModule(from: """
        interface I
        class Impl : I
        val value: I by object : I {
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testBodylessFunctionStopsBeforeCompanionObject() throws {
        let (ast, ctx) = try buildASTModule(from: """
        abstract class Host {
            abstract fun dropAll()
            companion object {
                fun reset() = 1
            }
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        let hasCompanion = ast.arena.decls.contains {
            guard case let .objectDecl(decl) = $0 else { return false }
            return decl.modifiers.contains(.companion)
        }
        #expect(hasCompanion)
    }
}

// The previous Swift tail loop is the parity reference. It shares the
// subparsers so the comparison isolates branch, stop, newline, and progress decisions.
// The focused corpus does not end with a when subject, so block parsing is shared directly.
