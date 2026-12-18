@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ReceiverSAMOverloadRankingTests {
    @Test func distinctDirectAndSamInputsChooseFromLambdaShape() throws {
        _ = try semaContext(from: """
        fun interface TextAction { fun call(value: String): Int }
        open class Base
        class Leaf : Base()
        fun Base.choose(block: (Int) -> Int): String = "direct"
        fun Leaf.choose(block: TextAction): Int = 2
        fun checkImplicit(): String {
            val result = Leaf().choose { 42 }
            return result
        }
        fun checkExplicitDirect(): String {
            val result = Leaf().choose { value: Int -> value }
            return result
        }
        fun checkExplicitSam(): Int {
            val result = Leaf().choose { value: String -> value.length }
            return result
        }
        fun checkTyped(): String {
            val op: (Int) -> Int = { 42 }
            val result = Leaf().choose(op)
            return result
        }
        """)
    }
    @Test func adaptedSamResultMustBeCompatibleToPruneDirectFunction() throws {
        _ = try semaContext(from: """
        fun interface TextAction { fun call(value: Int): String }
        open class Base
        class Leaf : Base()
        fun Base.render(block: (Int) -> Int): String = "direct"
        fun Leaf.render(block: TextAction): Int = 2
        fun Base.format(block: (Int) -> Any): String = "direct"
        fun Leaf.format(block: TextAction): Int = 2
        fun checkIncompatibleReturn(): String {
            val result = Leaf().render { 42 }
            return result
        }
        fun checkCovariantReturn(): Int {
            val result = Leaf().format { "hello" }
            return result
        }
        """)
    }
}
