import Testing
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation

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

@Suite
struct WhenBranchMergeCapacityTests {
    @Test(arguments: [66, 67, 256])
    func handlesLargeExpressionsAndStatements(branchCount: Int) throws {
        let branches = (0..<(branchCount - 1)).map { "\($0) -> \($0)" }.joined(separator: "\n")
        _ = try semaContext(from: """
        fun expression(x: Int): Int = when (x) {
            \(branches)
            else -> 0
        }

        fun statement(x: Int) {
            when (x) {
                \(branches)
                else -> 0
            }
        }
        """, includeStdlib: false)
    }

    @Test
    func preservesBothMasksWithNoLocalEvidence() {
        var terminal = Array(repeating: false, count: 512)
        terminal[66] = true
        let plan = LeanWhenBranchMergePlanner.plan(
            isExhaustive: true, isStatementContext: false,
            branchIsNothing: terminal, localInitializationEvidence: []
        )
        let completing = terminal.indices.filter { $0 != 66 }
        #expect(plan.completingBranchIndices == completing)
        #expect(plan.initializationBranchIndices == completing)
        #expect(plan.initializedLocalCandidates.isEmpty)
    }

    @Test
    func reservesLocalResultsWhenThereAreNoBranches() {
        let plan = LeanWhenBranchMergePlanner.plan(
            isExhaustive: false, isStatementContext: true,
            branchIsNothing: [], localInitializationEvidence: Array(repeating: [], count: 128)
        )
        #expect(plan.includesIncomingState)
        #expect(plan.resultIsUnit)
        #expect(plan.initializedLocalCandidates == Array(repeating: false, count: 128))
    }
}

@Suite("When branch merge Lean planner")
struct WhenBranchMergeLeanTests {

    @Test("Production when merges exclude terminal branches and preserve fallthrough")
    func productionMergeSemantics() throws {
        _ = try semaContext(
            from: """
            fun readAfterTerminal(flag: Boolean): Int {
                val value: Int
                when (flag) {
                    true -> value = 1
                    false -> return 0
                }
                return value
            }
            fun readAfterEveryBranch(flag: Boolean): Int {
                val value: Int
                when (flag) {
                    true -> value = 1
                    false -> value = 2
                }
                return value
            }
            fun rejectUninitializedCompletion(flag: Boolean): Int {
                val value: Int
                when (flag) {
                    true -> value = 1
                    false -> {}
                }
                return value
            }
            fun rejectNonExhaustiveFallthrough(value: Int): Int {
                val result: Int
                when (value) {
                    1 -> result = 1
                }
                return result
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0031", count: 2)],
            includeStdlib: false
        )
    }
}

@Suite
struct WhenSiblingRetryLeanTests {

    @Test
    func contextualizesGenericCallsAcrossSubjectAndSubjectlessBranches() throws {
        _ = try semaContext(from: """
            class Element
            open class ReadBox<out T>(val value: T)
            class MutableBox<T>(value: T) : ReadBox<T>(value) {
                fun accept(item: T): T = item
            }
            abstract class Probe {
                abstract fun <T> emptyMutable(): MutableBox<T>
                abstract fun <T> emptyRead(): ReadBox<T>

                fun check(flag: Boolean, ready: MutableBox<Element>, read: ReadBox<Element>) {
                    val mutable = when (flag) {
                        true -> emptyMutable()
                        else -> ready
                    }
                    mutable.accept(Element())

                    val readOnly = when {
                        flag -> read
                        else -> emptyRead()
                    }
                    val value: Element = readOnly.value

                    val widened: Long = when {
                        flag -> 1
                        else -> 2L
                    }
                    val callback: () -> Int = when {
                        flag -> ::first
                        else -> ::second
                    }
                    val result: Int = callback()
                }

                fun first(): Int = 1
                fun second(): Int = 2
                fun nullableSubject(value: Int?): Int = when (value) {
                    null -> 0
                    else -> value
                }
            }
            """, includeStdlib: false)
    }

    @Test
    func restoresFailedCallsAfterUntouchedErrorsInBranchOrder() throws {
        let ctx = try semaContext(from: """
            fun probe(tag: Int) {
                val result = when (tag) {
                    0 -> firstMissingCall()
                    1 -> missingValue
                    2 -> 42
                    else -> lastMissingCall()
                }
            }
            """, expecting: [
                .error("KSWIFTK-SEMA-0022", containing: "missingValue"),
                .error("KSWIFTK-SEMA-0023", containing: "firstMissingCall"),
                .error("KSWIFTK-SEMA-0023", containing: "lastMissingCall"),
            ], includeStdlib: false)
        let lines = ctx.errorDiagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(lines == [4, 3, 6])
    }
}
