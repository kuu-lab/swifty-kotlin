import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StatementKindLeanTests {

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
