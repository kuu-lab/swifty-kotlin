import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DoWhileScanLeanTests {
    // class encoding: while=1, <=2, >=3, (=4, )=5, [=6, ]=7, {=8, }=9, tmpls=10, tmple=11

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
