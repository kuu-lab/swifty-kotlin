#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct SafeCallArgumentDefiniteAssignmentTests {
    @Test
    func testAssignmentInsideSafeCallArgumentIsNotDefinite() throws {
        let sources = [
            """
            package blockArgument
            fun read(s: String?): Int {
                var x: Int
                s?.let(if (true) { x = 5; { _: String -> } } else { { _ -> } })
                return x
            }
            """,
            """
            package nestedContract
            fun read(s: String?): Int {
                var x: Int
                s?.takeIf(run { x = 5; { it.isEmpty() } })
                return x
            }
            """,
            """
            package definitelyNullReceiver
            fun read(): Int {
                var x: Int
                val s: String? = null
                s?.let(if (true) { x = 5; { _: String -> } } else { { _ -> } })
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], expecting: [.error("KSWIFTK-SEMA-0031")], includeStdlib: true)
        }
    }

    @Test
    func testAssignmentInsideSafeCallReceiverStaysDefinite() throws {
        let sources = [
            """
            package receiverAssignment
            fun read(s: String?): Int {
                var x: Int
                run { x = 5; s }?.let { _ -> }
                return x
            }
            """,
            """
            package plainCallArgument
            fun read(s: String): Int {
                var x: Int
                s.plus(run { x = 5; "a" })
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], includeStdlib: true)
        }
    }

    @Test
    func testElvisNothingFallbackKeepsArgumentAssignmentDefinite() throws {
        let sources = [
            """
            package elvisReturn
            fun read(s: String?): Int {
                var x: Int
                s?.plus(run { x = 5; "a" }) ?: return 0
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], includeStdlib: true)
        }
    }

    @Test
    func testValAssignedInSafeCallArgumentRejectsLaterReassignment() throws {
        let sources = [
            """
            package valReassign
            fun read(s: String?, b: Boolean): Int {
                val x: Int
                s?.plus(if (b) { x = 5; "a" } else { x = 6; "b" })
                x = 7
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], expecting: [.error("KSWIFTK-SEMA-0014")], includeStdlib: true)
        }
    }

    @Test
    func testElvisNothingFallbackAfterSafeCallChainKeepsEarlierArgumentAssignmentDefinite() throws {
        let sources = [
            """
            package elvisChain
            fun read(s: String?): Int {
                var x: Int
                s?.plus(run { x = 5; "a" })?.length ?: return 0
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], includeStdlib: true)
        }
    }

    @Test
    func testPossibleAssignmentSurvivesBlockAndBranchJoin() throws {
        let sources = [
            """
            package branchJoin
            fun read(s: String?, b: Boolean, c: Boolean): Int {
                val x: Int
                if (b) {
                    s?.plus(if (c) { x = 5; "a" } else { x = 6; "b" })
                } else {
                    x = 7
                }
                x = 8
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], expecting: [.error("KSWIFTK-SEMA-0014")], includeStdlib: true)
        }
    }

    @Test
    func testPossibleAssignmentFromBranchThatNeverCompletesIsDropped() throws {
        let sources = [
            """
            package nonCompletingBranch
            fun read(s: String?, b: Boolean, c: Boolean): Int {
                val x: Int
                if (b) {
                    s?.plus(if (c) { x = 5; "a" } else { x = 6; "b" })
                    try { println("work") } finally { return 0 }
                }
                x = 8
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], includeStdlib: true)
        }
    }

    @Test
    func testPossibleAssignmentSurvivesBranchWithLabeledReturnToInlineLambda() throws {
        let sources = [
            """
            package labeledReturnBranch
            fun read(s: String?, b: Boolean, c: Boolean, d: Boolean): Int {
                val x: Int
                if (b) {
                    s?.plus(if (c) { x = 5; "a" } else { x = 6; "b" })
                    run<Int> {
                        if (d) return@run 1
                        throw IllegalStateException()
                    }
                }
                x = 8
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], expecting: [.error("KSWIFTK-SEMA-0014")], includeStdlib: true)
        }
    }

    @Test
    func testPossibleAssignmentIsDroppedWhenFinallyAlwaysExitsAfterLambdaReturn() throws {
        let sources = [
            """
            package lambdaReturnThenFinallyExit
            fun read(s: String?, b: Boolean, c: Boolean, d: Boolean): Int {
                val x: Int
                if (b) {
                    s?.plus(if (c) { x = 5; "a" } else { x = 6; "b" })
                    try {
                        run<Int> {
                            if (d) return@run 1
                            throw IllegalStateException()
                        }
                    } finally {
                        return 0
                    }
                }
                x = 8
                return x
            }
            """,
        ]
        for source in sources {
            _ = try semaContext(from: [source], includeStdlib: true)
        }
    }
}

@Suite
struct SafeChainIndexedAccessTests {
    @Test func safeChainIndexedAccessResolvesOperatorOnNonNullReceiver() throws {
        let ctx = try semaContext(from: """
        class StreamConfig
        class SourceConfig(val streamConfigs: Map<String, StreamConfig>)
        class Box(val values: List<Int>)
        class Token(val value: Int)
        operator fun Token?.get(index: Int): Int = (this?.value ?: 0) + index
        class TokenSource(val token: Token)

        fun mapLookup(source: SourceConfig?, name: String): StreamConfig? = source?.streamConfigs[name]
        fun listLookup(box: Box?): Int? = box?.values[0]
        fun nonNullAssertLookup(box: Box?): Int = box?.values!![0]
        fun tokenLookup(source: TokenSource?): Int? = source?.token[0]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var nullableIndexedCount = 0
        var assertedIndexedCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .indexedAccess(receiver, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let type = try #require(sema.bindings.exprType(for: id))
            if case .safeMemberCall = ast.arena.expr(receiver) {
                nullableIndexedCount += 1
                #expect(sema.types.nullability(of: type) == .nullable)
            } else if case .nullAssert = ast.arena.expr(receiver) {
                assertedIndexedCount += 1
                #expect(sema.types.nullability(of: type) == .nonNull)
            }
        }
        #expect(nullableIndexedCount == 3)
        #expect(assertedIndexedCount == 1)
    }

    @Test func safeChainIndexedAccessRejectsNullableMemberAndParentheses() throws {
        let ctx = try semaContext(from: """
        class NullableConfig(val streamConfigs: Map<String, String>?)
        class NonNullConfig(val streamConfigs: Map<String, String>)

        fun nullablePropertyLookup(source: NullableConfig?): String? = source?.streamConfigs["x"]
        fun parenthesizedLookup(source: NonNullConfig?): String? = (source?.streamConfigs)["x"]
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func safeChainIndexedAccessSupportsNestedNonNullElements() throws {
        let ctx = try semaContext(from: """
        class Matrix(val rows: List<List<Int>>)

        fun nestedLookup(box: Matrix?): Int? = box?.rows[1][0]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func safeChainIndexedAccessRejectsNestedNullableElements() throws {
        let ctx = try semaContext(from: """
        class Matrix(val rows: List<List<Int>?>)

        fun nestedLookup(box: Matrix?): Int? = box?.rows[0][0]
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
