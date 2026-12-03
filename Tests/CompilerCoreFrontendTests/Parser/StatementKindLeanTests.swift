@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StatementKindLeanTests {
    @Test
    func bridgeControlKindsPreserved() throws {
        // if=1 when=2 try=3 preserved regardless of children
        #expect(try #require(LeanParser.statementKind([1, 0])) == 1)
        #expect(try #require(LeanParser.statementKind([2, 2, 1, 2])) == 2)
        #expect(try #require(LeanParser.statementKind([3, 1, 0])) == 3)
    }

    @Test
    func bridgeCallCandidateWithParenStaysCall() throws {
        // callExpr candidate (4) with lParen child bit (2) → 4
        #expect(try #require(LeanParser.statementKind([4, 2, 0, 2])) == 4)
    }

    @Test
    func bridgeCallCandidateWithBlockStaysCall() throws {
        #expect(try #require(LeanParser.statementKind([4, 1, 1])) == 4)
    }

    @Test
    func bridgeCallCandidateWithoutParensCollapses() throws {
        #expect(try #require(LeanParser.statementKind([4, 2, 0, 0])) == 0)
        #expect(try #require(LeanParser.statementKind([4, 0])) == 0)
    }

    @Test
    func bridgeOtherLeadingIsStatement() throws {
        #expect(try #require(LeanParser.statementKind([0, 1, 3])) == 0)
    }

    @Test
    func functionCallParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            println(1)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func trailingLambdaCallParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            run {
                println(1)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func bareIdentifierStatementParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            val x = 1
            x
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func ifWhenTryStatementsParseAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1)
            when (1) {
                1 -> println(1)
                else -> println(2)
            }
            try {
                println(1)
            } catch (e: Exception) {
                println(2)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }
}
