@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct InlineBodyScanLeanTests {
    @Test
    func bridgeEOFConsumption() throws {
        // count=2, flags=0, [x, x] → 2
        #expect(try #require(LeanParser.inlineBodyScan([2, 0, 0, 0])) == 2)
    }

    @Test
    func bridgeElseStopsWithFlag() throws {
        // flags bit1 = stopElse; [x, else] → 1
        #expect(try #require(LeanParser.inlineBodyScan([2, 2, 0, 16])) == 1)
        // without flag → 2
        #expect(try #require(LeanParser.inlineBodyScan([2, 0, 0, 16])) == 2)
    }

    @Test
    func bridgeCommaStopsWithFlag() throws {
        // flags bit3 = stopComma; [x, comma] → 1
        #expect(try #require(LeanParser.inlineBodyScan([2, 8, 0, 64])) == 1)
    }

    @Test
    func bridgeCatchFinallyStopsWithFlag() throws {
        // flags bit2 = stopCF; [x, catch] → 1
        #expect(try #require(LeanParser.inlineBodyScan([2, 4, 0, 32])) == 1)
    }

    @Test
    func bridgeNestedBoundariesConsumed() throws {
        // [lparen, else, rparen, else] with stopElse → 3
        #expect(try #require(LeanParser.inlineBodyScan([4, 2, 1, 16, 2, 16])) == 3)
    }

    @Test
    func bridgeTemplateBoundariesConsumed() throws {
        // [x, tmpls, else, tmple, else] with stopElse → 4
        #expect(try #require(LeanParser.inlineBodyScan([5, 2, 0, 7, 16, 8, 16])) == 4)
    }

    @Test
    func ifElseParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1) else println(2)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func tryCatchFinallyParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            try println(1) catch (e: Exception) println(2) finally println(3)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func whenEntryBodiesParseEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else -> println(2)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func multilineIfElseParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true)
                println(1)
            else
                println(2)
        }
        """, includeStdlib: false)
        _ = ast
    }
}
