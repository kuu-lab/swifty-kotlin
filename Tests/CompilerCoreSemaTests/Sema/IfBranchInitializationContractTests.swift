@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IfBranchInitializationContractTests {
    @Test
    func joinsMultipleLocalsAcrossAllReachingBranches() throws {
        let ctx = try semaContext(from: """
        fun both(flag: Boolean): Int {
            var number: Int
            var other: Int
            if (flag) { number = 1; other = 2 } else { number = 3; other = 4 }
            return number + other
        }
        fun onlyElse(flag: Boolean): Int {
            var number: Int
            var other: Int
            if (flag) { return 0 } else { number = 1; other = 2 }
            return number + other
        }
        fun onlyThen(flag: Boolean): Int {
            var number: Int
            var other: Int
            if (flag) { number = 1; other = 2 } else { return 0 }
            return number + other
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func doesNotInitializeLocalMissingFromAReachingBranch() throws {
        let ctx = try semaContext(from: """
        fun missing(flag: Boolean): Int {
            var number: Int
            var other: Int
            if (flag) { number = 1; other = 2 } else { other = 3 }
            return number + other
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0031", severity: .error).count == 1)
    }
}
