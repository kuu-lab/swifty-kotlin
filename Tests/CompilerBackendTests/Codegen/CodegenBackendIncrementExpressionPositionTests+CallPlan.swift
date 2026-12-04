@testable import CompilerCore
import Testing

extension CodegenBackendIncrementExpressionPositionTests {
    @Test
    func testOperatorCallPlanMatchesArgumentLayoutAndDispatch() {
        for hasReceiver in [false, true] {
            for omitted in [false, true] {
                for external in [false, true] {
                    for externalStub in [false, true] {
                        let plan = LeanIncrementDecrementCallPlanner.plan(
                            hasDispatchReceiver: hasReceiver,
                            hasOmittedDefaults: omitted,
                            hasExternalCallee: external,
                            hasExternalStub: externalStub
                        )
                        let usesStub = omitted && (!external || externalStub)
                        let groups: [LeanIncrementDecrementCallPlanner.ArgumentGroup] = [.captures]
                            + (hasReceiver ? [.dispatchReceiver] : [])
                            + [.target, .context, .normalized, .reified]
                            + (usesStub ? [.defaultMasks] : [])
                        #expect(plan.arguments == groups)
                        #expect(plan.virtualUsesDispatchReceiver == hasReceiver)
                        #expect(plan.usesDefaultStub == usesStub)
                        #expect(plan.ordinaryDispatches == (usesStub ? [] : [.runtimeCollection, .virtual, .direct]))
                    }
                }
            }
        }
    }

    @Test
    func testIndexedPrefixAndPostfixEvaluateTargetAndVirtualOperatorOnce() throws {
        let source = """
        open class Counter(val value: Int) {
            open operator fun inc(): Counter = Counter(-1)
            open operator fun dec(): Counter = Counter(-1)
        }

        class StepCounter(value: Int) : Counter(value) {
            override fun inc(): Counter {
                println("inc")
                return StepCounter(value + 3)
            }
            override fun dec(): Counter {
                println("dec")
                return StepCounter(value - 2)
            }
        }

        fun getArray(values: Array<Counter>): Array<Counter> {
            println("array")
            return values
        }

        fun getIndex(): Int {
            println("index")
            return 0
        }

        fun main() {
            val values = arrayOf<Counter>(StepCounter(10))
            val old = getArray(values)[getIndex()]++
            println("post=${old.value}/${values[0].value}")
            val new = --getArray(values)[getIndex()]
            println("pre=${new.value}/${values[0].value}")
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "IndexedVirtualIncDecEvaluation",
            expected: """
            array
            index
            inc
            post=10/13
            array
            index
            dec
            pre=11/11

            """
        )
    }
}
