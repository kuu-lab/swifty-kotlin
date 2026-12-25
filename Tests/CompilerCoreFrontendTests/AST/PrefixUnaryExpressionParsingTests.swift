import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrefixUnaryExpressionParsingTests {
    @Test
    func prefixUnaryExpressionsParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int, b: Boolean) {
            val a = -x
            val c = +x
            val d = !b
            val e = !!b
            val f = -2147483648
            val g = -(-x)
            val h = -2_147_483_648
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func prefixIncrementAndDecrementParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo() {
            var x = 1
            ++x
            --x
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func bangBeforeIsRemainsNonPrefixOperatorContext() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Any) {
            if (x !is String) println(x)
            if (x !in listOf(1, 2)) println(x)
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}
