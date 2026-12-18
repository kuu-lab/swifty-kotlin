import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct WhenBranchHeaderLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }

    @Test
    func whenBranchesParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                2 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func guardedElseWhenBranchParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else if x > 0 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func multilineGuardedElseParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else if
                    x > 0 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}
