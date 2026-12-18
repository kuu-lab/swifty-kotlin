import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
