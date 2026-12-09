@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionLiteralOfLeanMigrationTests {
    @Test
    func onlyOperatorOfDeclarationsReceiveOrderedDiagnostics() throws {
        let ctx = try semaContext(
            from: """
            class C {
                companion object {
                    fun of(vararg plain: String): C = C()
                    operator fun of(first: Int): C = C()
                    operator fun invoke(vararg other: Int): C = C()
                    operator fun of(second: Boolean): C = C()
                }
            }
            """,
            expecting: [
                .error(
                    "KSWIFTK-SEMA-0455",
                    containing: "one of the overloads of operator 'of' must have a single 'vararg' parameter.",
                    count: 2
                ),
            ],
            includeStdlib: false
        )
        let ranges = ctx.errorDiagnostics.compactMap(\.primaryRange)
        #expect(ranges.map { ctx.sourceManager.lineColumn(of: $0.start).line } == [4, 6])
        #expect(ranges.map { ctx.sourceManager.lineColumn(of: $0.end).line } == [4, 6])
    }

    @Test
    func operatorOfWithTrailingVarargSuppressesAllOverloadDiagnostics() throws {
        _ = try semaContext(
            from: """
            class C {
                companion object {
                    operator fun of(first: Boolean): C = C()
                    operator fun of(first: Int, vararg rest: String): C = C()
                    operator fun of(last: String): C = C()
                }
            }
            """,
            includeStdlib: false
        )
    }

    @Test
    func operatorOfPlacementChecksCompanionMembership() throws {
        let ctx = try semaContext(
            from: """
            operator fun Int.of(): Int = 0
            class C {
                companion object {
                    operator fun of(vararg values: Int): C = C()
                    fun nested() {
                        operator fun of(): Int = 0
                    }
                }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0439", containing: "must be a member of companion", count: 2)],
            includeStdlib: false
        )
        let ranges = ctx.errorDiagnostics.compactMap(\.primaryRange)
        #expect(ranges.map { ctx.sourceManager.lineColumn(of: $0.start).line }.sorted() == [1, 6])
    }
}
