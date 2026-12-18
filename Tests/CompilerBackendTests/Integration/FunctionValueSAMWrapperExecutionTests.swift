#if canImport(Testing)
import Testing

@Suite
struct FunctionValueSAMWrapperExecutionTests {
    @Test
    func nullableAndDirectWrappersPreserveEvaluationOrder() throws {
        let optimized = TestOptimization.defaultLevel == .O2
        try assertKotlinOutput(
            """
            fun interface Action { fun run() }

            var trace = 0

            fun record(step: Int) {
                trace = trace * 10 + step
            }

            fun argument(step: Int): Int {
                record(step)
                return step
            }

            fun nullableAction(present: Boolean): (() -> Unit)? {
                record(2)
                if (!present) return null
                return { record(6) }
            }

            fun directAction(): () -> Unit {
                record(2)
                return { record(7) }
            }

            fun accept(before: Int, action: Action?, after: Int) {
                record(4)
                if (action == null) record(5) else action.run()
            }

            fun verifyTrace(expected: Int) {
                val matching: Int? = if (trace == expected) trace else null
                matching!!
            }

            fun main() {
                accept(argument(1), nullableAction(false), argument(3))
                verifyTrace(12345)

                trace = 0
                accept(argument(1), nullableAction(true), argument(3))
                verifyTrace(12346)

                trace = 0
                accept(argument(1), directAction(), argument(3))
                verifyTrace(12347)
            }
            """,
            moduleName: "FunctionValueSAMWrapperOrder",
            expected: "",
            optLevel: optimized ? .O2 : .O0,
            includeStdlib: false
        )
    }
}
#endif
