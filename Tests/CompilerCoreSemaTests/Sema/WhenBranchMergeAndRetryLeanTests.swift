import Testing
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation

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
