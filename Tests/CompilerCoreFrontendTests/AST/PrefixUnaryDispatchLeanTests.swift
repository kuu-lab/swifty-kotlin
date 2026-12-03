@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PrefixUnaryDispatchLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }
    private func dispatch(_ current: UInt64, _ next: UInt64 = 0) -> UInt64? {
        LeanParser.prefixUnaryDispatch([2, current, next])
    }

    @Test
    func bridgeSelectsPrefixUnaryActions() throws {
        #expect(try #require(dispatch(bit(0))) == 1)
        #expect(try #require(dispatch(bit(1))) == 2)
        #expect(try #require(dispatch(bit(2), bit(7))) == 0)
        #expect(try #require(dispatch(bit(2), bit(8))) == 0)
        #expect(try #require(dispatch(bit(2))) == 3)
        #expect(try #require(dispatch(bit(3), bit(9))) == 4)
        #expect(try #require(dispatch(bit(3))) == 5)
        #expect(try #require(dispatch(bit(4))) == 6)
        #expect(try #require(dispatch(bit(5))) == 7)
        #expect(try #require(dispatch(bit(6))) == 7)
        #expect(try #require(dispatch(0)) == 0)
    }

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
