#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct UnclosedStatementDelimiterLeanTests {

    @Test
    func multilineParenthesizedExpressionStillFormsOneStatement() throws {
        let source = """
        fun main() {
            foo(
                1
            )
            val x = 2
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error })
        #expect(!ast.files.isEmpty)
    }
}
#endif
