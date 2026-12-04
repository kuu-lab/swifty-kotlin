#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct FunctionValueSAMWrapperExecutionTests {
    @Test(arguments: [OptimizationLevel.O0, .O2])
    func nullableAndDirectWrappersPreserveEvaluationOrder(optLevel: OptimizationLevel) throws {
        try assertKotlinOutput(
            """
            fun interface Action { fun run() }

            fun mark(label: String): Int {
                println(label)
                return 0
            }

            fun nullableAction(present: Boolean): (() -> Unit)? {
                println("make nullable")
                if (!present) return null
                return { println("invoke nullable") }
            }

            fun directAction(): () -> Unit {
                println("make direct")
                return { println("invoke direct") }
            }

            fun accept(before: Int, action: Action?, after: Int) {
                println("accept")
                if (action == null) println("null") else action.run()
            }

            fun main() {
                accept(mark("before"), nullableAction(false), mark("after"))
                accept(mark("before"), nullableAction(true), mark("after"))
                accept(mark("before"), directAction(), mark("after"))
            }
            """,
            moduleName: "FunctionValueSAMWrapperOrder",
            expected: """
            before
            make nullable
            after
            accept
            null
            before
            make nullable
            after
            accept
            invoke nullable
            before
            make direct
            after
            accept
            invoke direct

            """,
            optLevel: optLevel,
            includeStdlib: false
        )
    }
}
#endif
