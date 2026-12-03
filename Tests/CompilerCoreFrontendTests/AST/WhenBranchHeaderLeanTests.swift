@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct WhenBranchHeaderLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }
    private var ident: UInt64 { bit(36) | bit(38) }
    private var newlineIdent: UInt64 { ident | bit(39) }
    private var arrow: UInt64 { bit(9) }
    private var ifKeyword: UInt64 { bit(35) | bit(38) }
    private var elseKeyword: UInt64 { bit(34) }
    private var semicolon: UInt64 { bit(8) }

    private func scan(_ words: [UInt64]) -> Bool? {
        LeanParser.whenBranchHeader([UInt64(words.count)] + words)
    }

    @Test
    func bridgeAcceptsPlainAndElseHeaders() throws {
        #expect(try #require(scan([ident, arrow])))
        #expect(try #require(scan([newlineIdent, arrow])))
        #expect(try #require(scan([elseKeyword, arrow])))
    }

    @Test
    func bridgeRejectsNewlineBoundaryWithoutContinuation() throws {
        #expect(try #require(scan([ident, newlineIdent, arrow])) == false)
    }

    @Test
    func bridgeAllowsNewlineInfixContinuation() throws {
        let newlinePlus = bit(20) | bit(39)
        #expect(try #require(scan([ident, newlinePlus, arrow])))
    }

    @Test
    func bridgeRequiresGuardedElseArrow() throws {
        #expect(try #require(scan([elseKeyword, ifKeyword, ident, arrow])))
        #expect(try #require(scan([elseKeyword, ifKeyword, ident, semicolon])) == false)
    }

    @Test
    func nestedArrowDoesNotTerminateHeader() throws {
        let lparen = bit(0) | bit(38)
        let rparen = bit(1)
        #expect(try #require(scan([ident, lparen, arrow, rparen, arrow])))
    }

    @Test
    func whenBranchesParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                2 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func guardedElseWhenBranchParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else if x > 0 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func multilineGuardedElseParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else if
                    x > 0 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}
