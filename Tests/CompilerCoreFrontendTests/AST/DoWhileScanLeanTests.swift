@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct DoWhileScanLeanTests {
    // class encoding: while=1, <=2, >=3, (=4, )=5, [=6, ]=7, {=8, }=9, tmpls=10, tmple=11

    @Test
    func bridgeFindsTopLevelWhile() throws {
        // [x, while] from 0 → found at 1 → encoded 2
        let result = try #require(LeanParser.doWhileScan([2, 0, 0, 1]))
        #expect(result == 2)
    }

    @Test
    func bridgeFirstTokenNeverMatches() throws {
        // [while] from 0 → not found
        let result = try #require(LeanParser.doWhileScan([1, 0, 1]))
        #expect(result == 0)
    }

    @Test
    func bridgeNestedWhileHidden() throws {
        // [x, {, while, }, while] → found at 4 → encoded 5
        let result = try #require(LeanParser.doWhileScan([5, 0, 0, 8, 1, 9, 1]))
        #expect(result == 5)
    }

    @Test
    func bridgeUnclosedBraceHidesAll() throws {
        // [x, {, while] → none
        let result = try #require(LeanParser.doWhileScan([3, 0, 0, 8, 1]))
        #expect(result == 0)
    }

    @Test
    func bridgeTemplateBlocks() throws {
        // [x, tmpls, while, tmple, while] → found at 4 → encoded 5
        let result = try #require(LeanParser.doWhileScan([5, 0, 0, 10, 1, 11, 1]))
        #expect(result == 5)
    }

    @Test
    func bridgeStartIndexRespected() throws {
        // [x, while] from 1 → none (first scanned token can't match)
        let result = try #require(LeanParser.doWhileScan([2, 1, 0, 1]))
        #expect(result == 0)
    }

    @Test
    func doWhileLoopParses() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do {
                println(1)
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
    func nestedWhileInBodyDoesNotEndDoLoop() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do
                while (false) { println(1) }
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
    func singleStatementBodyDoWhileParses() throws {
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
    func standaloneWhileLoopUnaffected() throws {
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
