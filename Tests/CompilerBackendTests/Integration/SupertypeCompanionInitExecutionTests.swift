@testable import CompilerCore
import Testing

@Suite
struct SupertypeCompanionInitExecutionTests {
    @Test
    func initializesCompanionsInInheritanceOrderOnce() throws {
        try checkInitializesCompanionsInInheritanceOrderOnce(optimized: TestOptimization.defaultLevel == .O2)
    }

    func checkInitializesCompanionsInInheritanceOrderOnce(optimized: Bool) throws {
        try assertKotlinOutput(
            """
            var trace = 0
            fun record(digit: Int): Int {
                trace = trace * 10 + digit
                return digit
            }

            class Leaf : Right, Intermediate(), Left, Last, Cut {
                override fun required() {}
                companion object { val value = record(6) }
            }

            interface Last {
                val defaultValue: Int get() = 0
                companion object { val value = record(3) }
            }

            interface Left : Shared
            interface Right : Shared {
                fun required()
                companion object { val skipped = record(9) }
            }

            interface Cut : CutParent {
                fun cut() {}
                companion object { val value = record(5) }
            }
            interface CutParent {
                fun parent() {}
                companion object { val value = record(4) }
            }

            open class Intermediate : Base()
            open class Base {
                companion object { val value = record(1) }
            }

            interface Shared {
                fun shared() {}
                companion object { val value = record(2) }
            }

            fun main() {
                println(Leaf.value)
                println(trace)
                Leaf()
                println(Leaf.value)
                println(trace)
            }
            """,
            moduleName: "SupertypeCompanionInitOrder",
            expected: "6\n123456\n6\n123456\n",
            optLevel: optimized ? .O2 : .O0,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }
}
