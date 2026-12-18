import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrefixUnaryDispatchLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }

    @Test
    func prefixUnaryExpressionsParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int, b: Boolean) {
            val a = -x
            val c = +x
            val d = !b
            val e = !!b
            val f = -2147483648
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
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}
