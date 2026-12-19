import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InlineBodyScanLeanTests {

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
