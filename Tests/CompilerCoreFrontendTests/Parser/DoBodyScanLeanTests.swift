@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct DoBodyScanLeanTests {
    @Test
    func shortDoBodyInLargeFileLeavesFollowingStatements() throws {
        let source = "fun demo() { do println(1) while (true); " + String(repeating: "1;", count: 2100) + " }"
        let (ast, _) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ast.arena.exprs.contains { if case .doWhileExpr = $0 { true } else { false } })
    }

    @Test
    func bridgeBasicConsumption() throws {
        // words [x, while] → consume 1
        let result = try #require(LeanParser.doBodyScan([2, 0, 8]))
        #expect(result == 1)
    }

    @Test
    func bridgeEOFStop() throws {
        let result = try #require(LeanParser.doBodyScan([2, 0, 0]))
        #expect(result == 2)
    }

    @Test
    func bridgeFirstWhileConsumed() throws {
        // while as first token does not stop an empty body
        let result = try #require(LeanParser.doBodyScan([2, 8, 0]))
        #expect(result == 2)
    }

    @Test
    func bridgeNestedWhileHidden() throws {
        // [lbrace, while, rbrace, while] → stops at index 3
        let result = try #require(LeanParser.doBodyScan([4, 5, 8, 6, 8]))
        #expect(result == 3)
    }

    @Test
    func bridgeSemicolonStopsAfterConsume() throws {
        // [x, semi, x] → 2
        let result = try #require(LeanParser.doBodyScan([3, 0, 16, 0]))
        #expect(result == 2)
    }

    @Test
    func bridgeStopOracleFirstToken() throws {
        // [stop, x] → 0 consumed
        let result = try #require(LeanParser.doBodyScan([2, 32, 0]))
        #expect(result == 0)
    }

    @Test
    func doWhileWithBracelessBodyParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do println(1) while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func doWhileWithBracedBodyUnaffected() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do {
                println(1)
                println(2)
            } while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func doWhileMultilineBracelessBodyParses() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do
                println(1)
            while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func plainWhileLoopUnaffected() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            while (true) {
                println(1)
            }
        }
        """, includeStdlib: false)
        let hasWhile = ast.arena.exprs.contains {
            if case .whileExpr = $0 { return true }
            return false
        }
        #expect(hasWhile)
    }
}
