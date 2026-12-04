@testable import CompilerTestSupport
import Testing

@Suite
struct ValPropertyInitializationLeanTests {
    @Test
    func distinctLoopLabelsKeepTheirOwnInitializationPaths() throws {
        _ = try semaContext(
            from: """
            class Box(flag: Boolean) {
                val common: Int
                val partial: Int
                init {
                    outer@ while (true) {
                        inner@ while (true) {
                            if (flag) {
                                common = 1
                                break@outer
                            }
                            partial = 2
                            break@inner
                        }
                        common = 3
                        break@outer
                    }
                    val snapshot = common
                    partial = 4
                }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0014", containing: "Val cannot be reassigned")],
            includeStdlib: false
        )
    }

    @Test
    func largeOverlappingBranchesPreservePossibleAndDefiniteFields() throws {
        let properties = (0 ..< 130).map { "val field\($0): Int" }.joined(separator: "\n")
        let firstBranch = (0 ... 64).map { "field\($0) = 1" }.joined(separator: "\n")
        let secondBranch = (64 ..< 130).map { "field\($0) = 2" }.joined(separator: "\n")
        _ = try semaContext(
            from: """
            class Box(flag: Boolean, failure: Throwable) {
                \(properties)
                init {
                    if (flag) {
                        \(firstBranch)
                    } else {
                        \(secondBranch)
                    }
                    val common = field64
                    val partial = field129
                    field129 = 3
                    throw failure
                }
            }
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0031", containing: "'field129'"),
                .error("KSWIFTK-SEMA-0014", containing: "Val cannot be reassigned"),
            ],
            includeStdlib: false
        )
    }
}
