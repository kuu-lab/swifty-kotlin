@testable import CompilerCore
import Foundation

#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendIncrementExpressionPositionTests {
    @Test
    func testUserDefinedIteratorOverInstanceFieldCollection() throws {
        let source = """
        class Entry(val first: Int, val second: Int)

        class EntryIterator(private val values: MutableList<Entry>) {
            private var index = 0
            operator fun hasNext(): Boolean = index < values.size
            operator fun next(): Entry = values[index++]
        }

        class EntryBag(private val values: MutableList<Entry>) {
            operator fun iterator(): EntryIterator = EntryIterator(values)
        }

        fun main() {
            val bag = EntryBag(mutableListOf(Entry(1, 2), Entry(3, 4), Entry(5, 6)))
            val entries = bag.iterator()
            var sum = 0
            while (entries.hasNext()) {
                val e = entries.next()
                sum += e.first + e.second
            }
            println("manual=" + sum)

            var forSum = 0
            for (e in EntryBag(mutableListOf(Entry(1, 2), Entry(3, 4)))) {
                forSum += e.first + e.second
            }
            println("forin=" + forSum)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "UserDefinedIteratorInstanceField",
            expected: "manual=21\nforin=10\n"
        )
    }

    @Test
    func testUserDefinedIteratorOverInstanceFieldIntArray() throws {
        let source = """
        class IntArrayIterator(private val values: IntArray) {
            private var index = 0
            operator fun hasNext(): Boolean = index < values.size
            operator fun next(): Int = values[index++]
        }

        class IntArrayBag(private val values: IntArray) {
            operator fun iterator(): IntArrayIterator = IntArrayIterator(values)
        }

        fun main() {
            var sum = 0
            for (v in IntArrayBag(intArrayOf(1, 2, 3, 4))) {
                sum += v
            }
            println("intarray=" + sum)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "UserDefinedIteratorIntArrayField",
            expected: "intarray=10\n"
        )
    }

    @Test
    func testIncrementDecrementWritesBackNullableSmartcastValues() throws {
        let source = """
        class FloatCounter(initial: Float) {
            private var raw = initial
            var value: Float
                get() = raw
                set(newValue) { raw = newValue }
        }

        fun main() {
            var i: Int?
            i = 10
            val oldI = i++
            println("int=$oldI/$i")

            var statementByte: Byte? = 0
            if (statementByte != null) statementByte--
            println("statement-byte=$statementByte")

            var byte: Byte? = 0
            if (byte != null) {
                val oldByte = byte--
                println("byte=$oldByte/$byte")
            }

            var float: Float? = 1.0f
            if (float != null) {
                val oldFloat = float++
                println("float=$oldFloat/$float")
            }

            var prefix: Byte? = 1
            if (prefix != null) {
                val newPrefix = ++prefix
                println("prefix=$newPrefix/$prefix")
            }

            val values = mutableListOf(2)
            values[0]--
            println("element=${values[0]}")

            val counter = FloatCounter(1.0f)
            val oldProperty = counter.value++
            println("property=$oldProperty/${counter.value}")
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NullableSmartcastIncrementWriteback",
            expected: """
            int=10/11
            statement-byte=-1
            byte=0/-1
            float=1.0/2.0
            prefix=2/2
            element=1
            property=1.0/2.0

            """
        )
    }

    @Test
    func testIncrementDecrementExtensionOperatorWithDefaultArgument() throws {
        let source = """
        var result = "fail"

        class A

        operator fun A.inc(s: String = "OK"): A { result = s; return this }
        operator fun A.dec(s: String = "KO"): A { result = s; return this }

        fun main() {
            var a = A()
            a++
            ++a
            println(result)
            a--
            --a
            println(result)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "ExtensionIncDecDefaultArg",
            expected: "OK\nKO\n"
        )
    }

    @Test
    func testIncrementDecrementLocalOperatorCapturingDefaultArgument() throws {
        let source = """
        var result = "fail"

        class A

        fun main() {
            val tag = "OK"
            operator fun A.inc(s: String = tag): A { result = s; return this }
            var a = A()
            a++
            println(result)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "LocalIncDefaultCapture",
            expected: "OK\n"
        )
    }

    @Test
    func testPostfixIncrementPassesCapturesToLocalExtensionOperator() throws {
        let source = """
        fun box(): String {
            val sb = StringBuilder()
            operator fun String.inc(): String {
                sb.append(this)
                return this
            }
            var s = "A"
            s++
            return sb.toString()!!
        }

        fun main() { println(box()) }
        """
        try assertKotlinOutput(source, moduleName: "LocalExtensionIncrementCapture", expected: "A\n")
    }

}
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
#endif
