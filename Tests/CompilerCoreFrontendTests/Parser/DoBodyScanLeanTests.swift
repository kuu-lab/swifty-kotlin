import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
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
