@testable import CompilerCore
import Foundation

#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendAtomicExtendedEdgeCasesTests {

    @Test
    func testCodegenAtomicNativePtrConstructorLinksAndStoresInitialValue() throws {
        let source = """
        @file:OptIn(
            kotlin.concurrent.atomics.ExperimentalAtomicApi::class,
            kotlinx.cinterop.ExperimentalForeignApi::class
        )
        import kotlin.concurrent.atomics.AtomicNativePtr
        import kotlin.internal.KsSymbolName
        import kotlinx.cinterop.COpaquePointer
        import kotlinx.cinterop.NativePtr
        import kotlinx.cinterop.StableRef

        @KsSymbolName("\(try runtimeABICallee("copaque_pointer_address"))")
        private external fun pointerAddress(pointer: COpaquePointer?): NativePtr

        fun main() {
            val first = pointerAddress(null)
            val reference = StableRef.create("second")
            val second = pointerAddress(reference.asCPointer())
            val atomic = AtomicNativePtr(first)
            println(atomic.value == first)
            atomic.value = second
            println(atomic.value == second)
            println(atomic.value != first)
            reference.dispose()
        }
        """
        try assertKotlinOutput(source, moduleName: "AtomicNativePtrConstructorLink", expected: "true\ntrue\ntrue\n")
    }

    @Test
    func testCodegenAtomicScalarOperations() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicInt
        import kotlin.concurrent.atomics.fetchAndIncrement
        import kotlin.concurrent.atomics.fetchAndDecrement
        import kotlin.concurrent.atomics.incrementAndFetch
        import kotlin.concurrent.atomics.fetchAndUpdate
        import kotlin.concurrent.atomics.updateAndFetch
        import kotlin.concurrent.atomics.AtomicLong
        import kotlin.concurrent.atomics.AtomicBoolean
        import kotlin.concurrent.atomics.AtomicReference
        import kotlin.concurrent.atomics.update

        fun main() {
            atomicIntCASSuccessReturnsTrueAndUpdatesValue()
            atomicIntCASFailureReturnsFalseAndLeavesValue()
            atomicIntCompareAndExchangeReturnsCurrentValue()
            atomicIntFetchAndIncrementReturnsOldValue()
            atomicIntInt32OverflowPreservesCASSemantics()
            atomicIntStoreAndLoad()
            atomicLongBasicOperations()
            atomicLongCASSuccessAndFailure()
            atomicLongCompareAndExchangeReturnsCurrentValue()
            atomicLongArithmeticOperations()
            atomicLongNegativeDeltaArithmetic()
            atomicBooleanLoadStoreExchange()
            atomicBooleanCASSuccessAndFailure()
            atomicBooleanCompareAndExchangeReturnsCurrentValue()
            atomicReferenceIdentityVsEqualityCAS()
            atomicReferenceCompareAndExchangeReturnsCurrentValue()
            atomicReferenceStringCompareAndExchangeUsesLoadedReference()
            atomicReferenceExchangeAndStore()
            atomicIntDefaultInitialValue()
            atomicIntUpdateFamily()
            atomicLongUpdateFamily()
            atomicReferenceUpdateFamily()
        }

        data class IdentityToken(val id: Int)
        data class ExchangeToken(val value: String)

        private fun atomicIntCASSuccessReturnsTrueAndUpdatesValue() {
            val a = AtomicInt(10)
            val result = a.compareAndSet(10, 20)
            println(result)
            println(a.load())
        }

        private fun atomicIntCASFailureReturnsFalseAndLeavesValue() {
            val a = AtomicInt(10)
            val result = a.compareAndSet(99, 20)
            println(result)
            println(a.load())
        }

        private fun atomicIntCompareAndExchangeReturnsCurrentValue() {
            val a = AtomicInt(5)
            // Success: returns old value (5), updates to 10
            println(a.compareAndExchange(5, 10))
            println(a.load())
            // Failure: returns current value (10), leaves unchanged
            println(a.compareAndExchange(99, 20))
            println(a.load())
        }

        private fun atomicIntFetchAndIncrementReturnsOldValue() {
            val a = AtomicInt(7)
            println(a.fetchAndIncrement())
            println(a.load())
            println(a.fetchAndDecrement())
            println(a.load())
            println(a.incrementAndFetch())
            println(a.load())
        }

        private fun atomicIntInt32OverflowPreservesCASSemantics() {
            val a = AtomicInt(Int.MAX_VALUE)
            println(a.incrementAndFetch())
            println(a.compareAndSet(Int.MIN_VALUE, 5))
            println(a.load())
        }

        private fun atomicIntStoreAndLoad() {
            val a = AtomicInt(0)
            println(a.load())
            a.store(42)
            println(a.load())
        }

        private fun atomicLongBasicOperations() {
            val a = AtomicLong(100L)
            println(a.load())
            a.store(200L)
            println(a.load())
            println(a.exchange(300L))
            println(a.load())
        }

        private fun atomicLongCASSuccessAndFailure() {
            val a = AtomicLong(50L)
            println(a.compareAndSet(50L, 60L))
            println(a.load())
            println(a.compareAndSet(99L, 70L))
            println(a.load())
        }

        private fun atomicLongCompareAndExchangeReturnsCurrentValue() {
            val a = AtomicLong(10L)
            println(a.compareAndExchange(10L, 20L))
            println(a.load())
            println(a.compareAndExchange(999L, 30L))
            println(a.load())
        }

        private fun atomicLongArithmeticOperations() {
            val a = AtomicLong(1L)
            println(a.addAndFetch(4L))
            println(a.fetchAndAdd(3L))
            println(a.load())
            println(a.fetchAndIncrement())
            println(a.load())
            println(a.fetchAndDecrement())
            println(a.load())
            println(a.incrementAndFetch())
            println(a.load())
        }

        private fun atomicLongNegativeDeltaArithmetic() {
            val a = AtomicLong(10L)
            println(a.addAndFetch(-3L))
            println(a.load())
            println(a.fetchAndAdd(-2L))
            println(a.load())
        }

        private fun atomicBooleanLoadStoreExchange() {
            val a = AtomicBoolean(false)
            println(a.load())
            a.store(true)
            println(a.load())
            println(a.exchange(false))
            println(a.load())
        }

        private fun atomicBooleanCASSuccessAndFailure() {
            val a = AtomicBoolean(true)
            println(a.compareAndSet(false, false))
            println(a.load())
            println(a.compareAndSet(true, false))
            println(a.load())
        }

        private fun atomicBooleanCompareAndExchangeReturnsCurrentValue() {
            val a = AtomicBoolean(false)
            // Success: returns old (false), updates to true
            println(a.compareAndExchange(false, true))
            println(a.load())
            // Failure: returns current (true), unchanged
            println(a.compareAndExchange(false, false))
            println(a.load())
        }

        private fun atomicReferenceIdentityVsEqualityCAS() {
            val current = IdentityToken(1)
            val equalButDistinct = IdentityToken(1)
            val replacement = IdentityToken(2)
            val ref = AtomicReference(current)
            // AtomicReference CAS compares references, not structural equality.
            println(ref.compareAndSet(equalButDistinct, replacement))
            println(ref.load() === current)
            println(ref.compareAndSet(current, replacement))
            println(ref.load() === replacement)
        }

        private fun atomicReferenceCompareAndExchangeReturnsCurrentValue() {
            val a = ExchangeToken("alpha")
            val b = ExchangeToken("beta")
            val c = ExchangeToken("gamma")
            val ref = AtomicReference(a)
            // Success: returns old value (a) and stores b.
            val old = ref.compareAndExchange(a, b)
            println(old === a)
            println(ref.load() === b)
            // Failure: returns current (b), unchanged.
            val cur = ref.compareAndExchange(c, a)
            println(cur === b)
            println(ref.load() === b)
        }

        private fun atomicReferenceStringCompareAndExchangeUsesLoadedReference() {
            val reference = AtomicReference("x")
            reference.store("y")
            val expected = reference.load()
            println(expected === reference.load())
            val old = reference.compareAndExchange(expected, "z")
            println(old === expected)
            println(reference.load())
        }

        private fun atomicReferenceExchangeAndStore() {
            val ref = AtomicReference("v1")
            // exchange returns old, stores new
            val prev = ref.exchange("v2")
            println(prev)
            println(ref.load())
            // store then load
            ref.store("v3")
            println(ref.load())
        }

        private fun atomicIntDefaultInitialValue() {
            val a = AtomicInt(0)
            println(a.load())
        }

        private fun atomicIntUpdateFamily() {
            val a = AtomicInt(10)
            a.update { it * 2 }
            println(a.load())
            val fetched = a.fetchAndUpdate { it - 3 }
            println(fetched)
            println(a.load())
            val new2 = a.updateAndFetch { it + 5 }
            println(new2)
            println(a.load())
        }

        private fun atomicLongUpdateFamily() {
            val a = AtomicLong(10L)
            a.update { it * 2L }
            println(a.load())
            val fetched = a.fetchAndUpdate { it - 3L }
            println(fetched)
            println(a.load())
            val new2 = a.updateAndFetch { it + 5L }
            println(new2)
            println(a.load())
        }

        private fun atomicReferenceUpdateFamily() {
            val a = AtomicReference("hello")
            a.update { it + "!" }
            println(a.load())
            val fetched = a.fetchAndUpdate { it + "?" }
            println(fetched)
            println(a.load())
            val fetchedNew = a.updateAndFetch { it.uppercase() + "~" }
            println(fetchedNew)
            println(a.load())
        }
        """
        let expected =
            "true\n20\n" +
            "false\n10\n" +
            "5\n10\n10\n10\n" +
            "7\n8\n8\n7\n8\n8\n" +
            "-2147483648\ntrue\n5\n" +
            "0\n42\n" +
            "100\n200\n200\n300\n" +
            "true\n60\nfalse\n60\n" +
            "10\n20\n20\n20\n" +
            "5\n5\n8\n8\n9\n9\n8\n9\n9\n" +
            "7\n7\n7\n5\n" +
            "false\ntrue\ntrue\nfalse\n" +
            "false\ntrue\ntrue\nfalse\n" +
            "false\ntrue\ntrue\ntrue\n" +
            "false\ntrue\ntrue\ntrue\n" +
            "true\ntrue\ntrue\ntrue\n" +
            "true\ntrue\nz\n" +
            "v1\nv2\nv3\n" +
            "0\n" +
            "20\n20\n17\n22\n22\n" +
            "20\n20\n17\n22\n22\n" +
            "hello!\nhello!\nhello!?\nHELLO!?~\nHELLO!?~\n"
        try assertKotlinOutput(source, moduleName: "AtomicScalarOperationsGrouped", expected: expected)
    }

    @Test
    func testCodegenAtomicReferenceArrayOperations() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicArray
        import kotlin.concurrent.atomics.atomicArrayOfNulls

        fun main() {
            atomicArrayFetchAndUpdateAt()
            atomicArrayUpdateAt()
            atomicArrayCompareAndSetAt()
            atomicArrayOfNullsFactory()
            atomicArrayOfFactory()
            atomicArrayUpdateAndFetchAt()
            atomicArrayOfBoxesPrimitiveElementsForIsChecks()
        }

        private fun atomicArrayFetchAndUpdateAt() {
            val arr = atomicArrayOfNulls<String>(1)
            arr.storeAt(0, "a")
            val old = arr.fetchAndUpdateAt(0) { (it ?: "") + "b" }
            println(old)
            println(arr.loadAt(0))
        }

        private fun atomicArrayUpdateAt() {
            val arr = atomicArrayOfNulls<String>(1)
            arr.storeAt(0, "a")
            arr.updateAt(0) { (it ?: "") + "b" }
            println(arr.loadAt(0))
        }

        private fun atomicArrayCompareAndSetAt() {
            val arr = atomicArrayOfNulls<String>(1)
            arr.storeAt(0, "a")
            val old = arr.loadAt(0)
            println(arr.compareAndSetAt(0, old, "b"))
            println(arr.loadAt(0))
            println(arr.compareAndSetAt(0, old, "c"))
            println(arr.loadAt(0))
        }

        private fun atomicArrayOfNullsFactory() {
            val arr = atomicArrayOfNulls<String>(2)
            println(arr.size)
            arr.storeAt(0, "first")
            arr.storeAt(1, "value")
            println(arr.loadAt(0))
            println(arr.loadAt(1))
        }

        private fun atomicArrayOfFactory() {
            val arr = AtomicArray(arrayOf("first", "value"))
            println(arr.size)
            println(arr.loadAt(0))
            println(arr.loadAt(1))
            arr.storeAt(1, "next")
            println(arr.loadAt(1))

            val empty = atomicArrayOfNulls<String>(0)
            println(empty.size)

            val source = arrayOf("spread", "values")
            val spread = AtomicArray(source)
            println(spread.size)
            println(spread.loadAt(0))
            println(spread.loadAt(1))
        }

        private fun atomicArrayUpdateAndFetchAt() {
            val arr = atomicArrayOfNulls<String>(1)
            arr.storeAt(0, "a")
            val new = arr.updateAndFetchAt(0) { (it ?: "") + "b" }
            println(new)
            println(arr.loadAt(0))
        }

        private fun atomicArrayOfBoxesPrimitiveElementsForIsChecks() {
            val mixed = AtomicArray(arrayOf<Any>(1.5, "x", 2.5, 7L, true))
            for (i in 0 until mixed.size) {
                val v = mixed.loadAt(i)
                println("${v is Double} ${v is Long} ${v is Boolean} ${v is String}")
            }
        }
        """
        let expected =
            "a\nab\n" +
            "ab\n" +
            "true\nb\nfalse\nb\n" +
            "2\nfirst\nvalue\n" +
            "2\nfirst\nvalue\nnext\n0\n2\nspread\nvalues\n" +
            "ab\nab\n" +
            "true false false false\nfalse false false true\ntrue false false false\nfalse true false false\nfalse false true false\n"
        try assertKotlinOutput(source, moduleName: "AtomicReferenceArrayOperationsGrouped", expected: expected)
    }

    @Test
    func testCodegenAtomicNumericArrayOperations() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.AtomicLongArray

        fun main() {
            atomicIntArrayBasicOperations()
            atomicIntArrayInitFactory()
            atomicIntArrayCASOperations()
            atomicIntArrayArithmeticOperations()
            atomicIntArrayInt32OverflowPreservesCASSemantics()
            atomicIntArrayFetchAndUpdateAt()
            atomicIntArrayIndexedStoreLoad()
            atomicLongArrayBasicOperations()
            atomicLongArrayInitFactory()
            atomicLongArrayCASOperations()
            atomicLongArrayArithmeticOperations()
            atomicLongArrayFetchAndUpdateAtThirdScenario()
            atomicLongArrayFetchAndUpdateAtSecondScenario()
            atomicIntArrayOOBLoadThrowsIndexOutOfBounds()
            atomicIntArrayOOBStoreThrowsIndexOutOfBounds()
            atomicLongArrayOOBLoadThrowsIndexOutOfBounds()
            atomicLongArrayOOBStoreThrowsIndexOutOfBounds()
        }

        private fun atomicIntArrayBasicOperations() {
            val arr = AtomicIntArray(3)
            println(arr.size)
            println(arr.loadAt(0))
            arr.storeAt(1, 42)
            println(arr.loadAt(1))
            println(arr.exchangeAt(1, 99))
            println(arr.loadAt(1))
        }

        private fun atomicIntArrayInitFactory() {
            val arr = AtomicIntArray(3) { it }
            println(arr.size)
            println(arr.loadAt(0))
            println(arr.loadAt(1))
            println(arr.loadAt(2))
        }

        private fun atomicIntArrayCASOperations() {
            val arr = AtomicIntArray(2)
            arr.storeAt(0, 10)
            println(arr.compareAndSetAt(0, 10, 20))
            println(arr.loadAt(0))
            println(arr.compareAndSetAt(0, 99, 30))
            println(arr.loadAt(0))
            println(arr.compareAndExchangeAt(0, 20, 50))
            println(arr.loadAt(0))
        }

        private fun atomicIntArrayArithmeticOperations() {
            val arr = AtomicIntArray(1)
            println(arr.addAndFetchAt(0, 5))
            println(arr.fetchAndAddAt(0, 3))
            println(arr.loadAt(0))
            println(arr.fetchAndIncrementAt(0))
            println(arr.loadAt(0))
            println(arr.incrementAndFetchAt(0))
            println(arr.loadAt(0))
            println(arr.fetchAndDecrementAt(0))
            println(arr.loadAt(0))
            println(arr.decrementAndFetchAt(0))
            println(arr.loadAt(0))
        }

        private fun atomicIntArrayInt32OverflowPreservesCASSemantics() {
            val arr = AtomicIntArray(1)
            arr.storeAt(0, Int.MAX_VALUE)
            println(arr.incrementAndFetchAt(0))
            println(arr.compareAndSetAt(0, Int.MIN_VALUE, 5))
            println(arr.loadAt(0))
        }

        private fun atomicIntArrayFetchAndUpdateAt() {
            val arr = AtomicIntArray(1)
            arr.storeAt(0, 10)
            val old = arr.fetchAndUpdateAt(0) { it * 2 }
            println(old)
            println(arr.loadAt(0))
            val fetched = arr.fetchAndUpdateAt(0) { it - 5 }
            println(fetched)
            println(arr.loadAt(0))
        }

        private fun atomicIntArrayIndexedStoreLoad() {
            val arr = AtomicIntArray(2)
            arr.storeAt(0, 7)
            arr.storeAt(1, 13)
            println(arr.loadAt(0))
            println(arr.loadAt(1))
        }

        private fun atomicLongArrayBasicOperations() {
            val arr = AtomicLongArray(3)
            println(arr.size)
            println(arr.loadAt(0))
            arr.storeAt(2, 100L)
            println(arr.loadAt(2))
            println(arr.exchangeAt(2, 200L))
            println(arr.loadAt(2))
        }

        private fun atomicLongArrayInitFactory() {
            val arr = AtomicLongArray(3) { index ->
                if (index == 0) 10L else if (index == 1) 20L else 30L
            }
            println(arr.size)
            println(arr.loadAt(0))
            println(arr.loadAt(1))
            println(arr.loadAt(2))
        }

        private fun atomicLongArrayCASOperations() {
            val arr = AtomicLongArray(1)
            arr.storeAt(0, 10L)
            println(arr.compareAndSetAt(0, 10L, 20L))
            println(arr.loadAt(0))
            println(arr.compareAndSetAt(0, 99L, 30L))
            println(arr.loadAt(0))
            println(arr.compareAndExchangeAt(0, 20L, 50L))
            println(arr.loadAt(0))
        }

        private fun atomicLongArrayArithmeticOperations() {
            val arr = AtomicLongArray(1)
            println(arr.addAndFetchAt(0, 5L))
            println(arr.fetchAndAddAt(0, 3L))
            println(arr.loadAt(0))
            println(arr.fetchAndIncrementAt(0))
            println(arr.loadAt(0))
            println(arr.incrementAndFetchAt(0))
            println(arr.fetchAndDecrementAt(0))
            println(arr.loadAt(0))
            println(arr.decrementAndFetchAt(0))
            println(arr.loadAt(0))
        }

        private fun atomicLongArrayFetchAndUpdateAtThirdScenario() {
            val arr = AtomicLongArray(1)
            arr.storeAt(0, 7L)
            val old = arr.fetchAndUpdateAt(0) { it * 3L }
            println(old)
            println(arr.loadAt(0))
            val fetched = arr.fetchAndUpdateAt(0) { it - 4L }
            println(fetched)
            println(arr.loadAt(0))
        }

        private fun atomicLongArrayFetchAndUpdateAtSecondScenario() {
            val arr = AtomicLongArray(1)
            arr.storeAt(0, 10L)
            val old = arr.fetchAndUpdateAt(0) { it * 2L }
            println(old)
            println(arr.loadAt(0))
            val fetched = arr.fetchAndUpdateAt(0) { it - 5L }
            println(fetched)
            println(arr.loadAt(0))
        }

        private fun atomicIntArrayOOBLoadThrowsIndexOutOfBounds() {
            val a = AtomicIntArray(3)
            try {
                val _ = a.loadAt(5)
                println("no exception")
            } catch (e: IndexOutOfBoundsException) {
                println("caught")
            }
        }

        private fun atomicIntArrayOOBStoreThrowsIndexOutOfBounds() {
            val a = AtomicIntArray(3)
            try {
                a.storeAt(10, 99)
                println("no exception")
            } catch (e: IndexOutOfBoundsException) {
                println("caught")
            }
        }

        private fun atomicLongArrayOOBLoadThrowsIndexOutOfBounds() {
            val a = AtomicLongArray(2)
            try {
                val _ = a.loadAt(7)
                println("no exception")
            } catch (e: IndexOutOfBoundsException) {
                println("caught")
            }
        }

        private fun atomicLongArrayOOBStoreThrowsIndexOutOfBounds() {
            val a = AtomicLongArray(2)
            try {
                a.storeAt(99, 1L)
                println("no exception")
            } catch (e: IndexOutOfBoundsException) {
                println("caught")
            }
        }
        """
        let expected =
            "3\n0\n42\n42\n99\n" +
            "3\n0\n1\n2\n" +
            "true\n20\nfalse\n20\n20\n50\n" +
            "5\n5\n8\n8\n9\n10\n10\n10\n9\n8\n8\n" +
            "-2147483648\ntrue\n5\n" +
            "10\n20\n20\n15\n" +
            "7\n13\n" +
            "3\n0\n100\n100\n200\n" +
            "3\n10\n20\n30\n" +
            "true\n20\nfalse\n20\n20\n50\n" +
            "5\n5\n8\n8\n9\n10\n10\n9\n8\n8\n" +
            "7\n21\n21\n17\n" +
            "10\n20\n20\n15\n" +
            "caught\n" +
            "caught\n" +
            "caught\n" +
            "caught\n"
        try assertKotlinOutput(source, moduleName: "AtomicNumericArrayOperationsGrouped", expected: expected)
    }

    @Test
    func testCodegenAtomicArithmeticAndExchangeOverloads() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicInt
        import kotlin.concurrent.atomics.incrementAndFetch
        import kotlin.concurrent.atomics.decrementAndFetch
        import kotlin.concurrent.atomics.fetchAndIncrement
        import kotlin.concurrent.atomics.fetchAndDecrement
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.AtomicLong
        import kotlin.concurrent.atomics.AtomicLongArray
        import kotlin.concurrent.atomics.AtomicArray
        import kotlin.concurrent.atomics.AtomicReference
        import kotlin.concurrent.atomics.atomicArrayOfNulls

        fun main() {
            atomicIncrementAndFetchOverloads()
            atomicFetchAndIncrementOverloads()
            atomicFetchAndDecrementOverloads()
            atomicFetchAndAddOverloads()
            atomicDecrementAndFetchOverloads()
            atomicAddAndFetchOverloads()
            atomicExchangeOverloads()
        }

        private fun atomicIncrementAndFetchOverloads() {
            val intValue = AtomicInt(1)
            println(intValue.incrementAndFetch())
            println(intValue.load())

            val longValue = AtomicLong(3L)
            println(longValue.incrementAndFetch())
            println(longValue.load())

            val intArray = AtomicIntArray(1)
            intArray.storeAt(0, 5)
            println(intArray.incrementAndFetchAt(0))
            println(intArray.loadAt(0))

            val longArray = AtomicLongArray(1)
            longArray.storeAt(0, 7L)
            println(longArray.incrementAndFetchAt(0))
            println(longArray.loadAt(0))
        }

        private fun atomicFetchAndIncrementOverloads() {
            val intValue = AtomicInt(1)
            println(intValue.fetchAndIncrement())
            println(intValue.load())

            val longValue = AtomicLong(3L)
            println(longValue.fetchAndIncrement())
            println(longValue.load())

            val intArray = AtomicIntArray(1)
            intArray.storeAt(0, 5)
            println(intArray.fetchAndIncrementAt(0))
            println(intArray.loadAt(0))

            val longArray = AtomicLongArray(1)
            longArray.storeAt(0, 7L)
            println(longArray.fetchAndIncrementAt(0))
            println(longArray.loadAt(0))
        }

        private fun atomicFetchAndDecrementOverloads() {
            val intValue = AtomicInt(2)
            println(intValue.fetchAndDecrement())
            println(intValue.load())

            val longValue = AtomicLong(4L)
            println(longValue.fetchAndDecrement())
            println(longValue.load())

            val intArray = AtomicIntArray(1)
            intArray.storeAt(0, 6)
            println(intArray.fetchAndDecrementAt(0))
            println(intArray.loadAt(0))

            val longArray = AtomicLongArray(1)
            longArray.storeAt(0, 8L)
            println(longArray.fetchAndDecrementAt(0))
            println(longArray.loadAt(0))
        }

        private fun atomicFetchAndAddOverloads() {
            val intValue = AtomicInt(1)
            println(intValue.fetchAndAdd(2))
            println(intValue.load())

            val longValue = AtomicLong(3L)
            println(longValue.fetchAndAdd(4L))
            println(longValue.load())

            val intArray = AtomicIntArray(1)
            intArray.storeAt(0, 5)
            println(intArray.fetchAndAddAt(0, 2))
            println(intArray.loadAt(0))

            val longArray = AtomicLongArray(1)
            longArray.storeAt(0, 7L)
            println(longArray.fetchAndAddAt(0, 3L))
            println(longArray.loadAt(0))
        }

        private fun atomicDecrementAndFetchOverloads() {
            val intValue = AtomicInt(2)
            println(intValue.decrementAndFetch())
            println(intValue.load())

            val longValue = AtomicLong(4L)
            println(longValue.decrementAndFetch())
            println(longValue.load())

            val intArray = AtomicIntArray(1)
            intArray.storeAt(0, 6)
            println(intArray.decrementAndFetchAt(0))
            println(intArray.loadAt(0))

            val longArray = AtomicLongArray(1)
            longArray.storeAt(0, 8L)
            println(longArray.decrementAndFetchAt(0))
            println(longArray.loadAt(0))
        }

        private fun atomicAddAndFetchOverloads() {
            val intValue = AtomicInt(1)
            println(intValue.addAndFetch(2))
            println(intValue.load())

            val longValue = AtomicLong(3L)
            println(longValue.addAndFetch(4L))
            println(longValue.load())

            val intArray = AtomicIntArray(1)
            intArray.storeAt(0, 5)
            println(intArray.addAndFetchAt(0, 2))
            println(intArray.loadAt(0))

            val longArray = AtomicLongArray(1)
            longArray.storeAt(0, 7L)
            println(longArray.addAndFetchAt(0, 3L))
            println(longArray.loadAt(0))
        }

        private fun atomicExchangeOverloads() {
            val intValue = AtomicInt(1)
            println(intValue.exchange(2))
            println(intValue.load())

            val longValue = AtomicLong(3L)
            println(longValue.exchange(4L))
            println(longValue.load())

            val refValue = AtomicReference("a")
            println(refValue.exchange("b"))
            println(refValue.load())

            val refArray = atomicArrayOfNulls<String>(1)
            refArray.storeAt(0, "x")
            println(refArray.exchangeAt(0, "y"))
            println(refArray.loadAt(0))

            val intArray = AtomicIntArray(1)
            intArray.storeAt(0, 5)
            println(intArray.exchangeAt(0, 6))
            println(intArray.loadAt(0))

            val longArray = AtomicLongArray(1)
            longArray.storeAt(0, 7L)
            println(longArray.exchangeAt(0, 8L))
            println(longArray.loadAt(0))
        }
        """
        let expected =
            "2\n2\n4\n4\n6\n6\n8\n8\n" +
            "1\n2\n3\n4\n5\n6\n7\n8\n" +
            "2\n1\n4\n3\n6\n5\n8\n7\n" +
            "1\n3\n3\n7\n5\n7\n7\n10\n" +
            "1\n1\n3\n3\n5\n5\n7\n7\n" +
            "3\n3\n7\n7\n7\n7\n10\n10\n" +
            "1\n2\n3\n4\na\nb\nx\ny\n5\n6\n7\n8\n"
        try assertKotlinOutput(source, moduleName: "AtomicArithmeticAndExchangeOverloadsGrouped", expected: expected)
    }

    @Test
    func testCodegenKotlinConcurrentAtomicArrayOperations() throws {
        let source = """
        @file:OptIn(kotlin.ExperimentalStdlibApi::class)
        import kotlin.concurrent.AtomicArray
        import kotlin.concurrent.AtomicIntArray
        import kotlin.concurrent.AtomicLongArray

        fun main() {
            legacyAtomicArrayOperations()
            kotlinConcurrentAtomicIntArrayOperations()
            kotlinConcurrentAtomicLongArrayOperations()
        }

        private fun legacyAtomicArrayOperations() {
            val values = AtomicArray(2) { "v$it" }
            println(values.length)
            println(values[0])
            values[0] = "updated"
            println(values.getAndSet(0, "exchanged"))
            println(values.compareAndSet(0, "exchanged", "cas"))
            println(values.compareAndExchange(0, "cas", "changed"))
            println(values.toString())
        }

        private fun kotlinConcurrentAtomicIntArrayOperations() {
            val values = AtomicIntArray(2)
            values.storeAt(0, 10)
            values[1] = 20
            println(values.loadAt(0))
            println(values[1])
            println(values.addAndFetchAt(0, 5))
            println(values.size)
        }

        private fun kotlinConcurrentAtomicLongArrayOperations() {
            val values = AtomicLongArray(2)
            values.storeAt(0, 10L)
            values[1] = 20L
            println(values.loadAt(0))
            println(values[1])
            println(values.addAndFetchAt(0, 5L))
            println(values.size)
        }
        """
        let expected =
            "2\nv0\nupdated\ntrue\ncas\n[changed, v1]\n" +
            "10\n20\n15\n2\n" +
            "10\n20\n15\n2\n"
        try assertKotlinOutput(source, moduleName: "KotlinConcurrentAtomicArrayOperationsGrouped", expected: expected)
    }

    @Test
    func testCodegenLegacyAtomicArrayConstructorsAndCopySemantics() throws {
        let source = """
        @file:OptIn(kotlin.ExperimentalStdlibApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        import kotlin.concurrent.AtomicArray

        fun main() {
            legacyAtomicArrayConstructorsAndCopySemantics()
        }

        private fun legacyAtomicArrayConstructorsAndCopySemantics() {
            val initialized = AtomicArray(2) { index -> index.toString() }
            val source = arrayOf("alpha", "beta")
            val copied = AtomicArray(source)
            source[0] = "x"
            println(initialized)
            println(copied)
        }
        """
        let expected =
            "[0, 1]\n[alpha, beta]\n"
        try assertKotlinOutput(source, moduleName: "LegacyAtomicArrayConstructors", expected: expected)
    }

    @Test
    func testCodegenKotlinConcurrentAtomicOperations() throws {
        let source = """
        import kotlin.concurrent.AtomicReference
        import kotlin.concurrent.AtomicInt
        import kotlin.concurrent.AtomicLong
        import kotlin.concurrent.AtomicBoolean

        fun main() {
            legacyAtomicReferenceStringCompareAndExchangeUsesLoadedReference()
            kotlinConcurrentAtomicIntLoadStore()
            kotlinConcurrentAtomicLongOperations()
            kotlinConcurrentAtomicReferenceOperations()
            atomicBooleanValueSetterWiresBoolStore()
            atomicIntValueSetterWiresIntStore()
        }

        private fun legacyAtomicReferenceStringCompareAndExchangeUsesLoadedReference() {
            val reference = AtomicReference("x")
            reference.value = "y"
            val expected = reference.value
            println(expected === reference.value)
            val old = reference.compareAndExchange(expected, "z")
            println(old)
            println(reference.value)
        }

        private fun kotlinConcurrentAtomicIntLoadStore() {
            val a = AtomicInt(5)
            println(a.load())
            a.store(10)
            println(a.load())
        }

        private fun kotlinConcurrentAtomicLongOperations() {
            val value = AtomicLong(5L)
            println(value.load())
            value.store(10L)
            println(value.load())
            println(value.addAndFetch(2L))
        }

        private fun kotlinConcurrentAtomicReferenceOperations() {
            val ref = AtomicReference("first")
            println(ref.load())
            ref.store("second")
            println(ref.exchange("third"))
            println(ref.load())
        }

        private fun atomicBooleanValueSetterWiresBoolStore() {
            val a = AtomicBoolean(false)
            a.value = true
            println(a.value)
        }

        private fun atomicIntValueSetterWiresIntStore() {
            val a = AtomicInt(0)
            a.value = 42
            println(a.value)
        }
        """
        let expected =
            "true\ny\nz\n" +
            "5\n10\n" +
            "5\n10\n12\n" +
            "first\nsecond\nthird\n" +
            "true\n" +
            "42\n"
        try assertKotlinOutput(source, moduleName: "KotlinConcurrentAtomicOperationsGrouped", expected: expected)
    }

    @Test
    func testCodegenNativeConcurrentAtomicReferenceOperations() throws {
        let source = """
        import kotlin.native.concurrent.AtomicReference
        import kotlin.native.concurrent.FreezableAtomicReference

        fun main() {
            nativeConcurrentAtomicReferenceBasicOperations()
            nativeConcurrentFreezableAtomicReferenceBasicOperations()
        }

        class Item(val name: String)

        private fun nativeConcurrentAtomicReferenceBasicOperations() {
            val a = Item("A")
            val b = Item("B")
            val c = Item("C")
            val ref = AtomicReference(a)

            println(ref.value.name)
            ref.value = b
            println(ref.value.name)

            val old = ref.getAndSet(c)
            println(old.name)
            println(ref.value.name)

            val cas1 = ref.compareAndSwap(c, a)
            println(cas1 === c)
            println(ref.value === a)

            val cas2 = ref.compareAndSwap(b, c)
            println(cas2 === a)
            println(ref.value === a)
        }

        private fun nativeConcurrentFreezableAtomicReferenceBasicOperations() {
            val a = Item("A")
            val b = Item("B")
            val c = Item("C")
            val ref = FreezableAtomicReference(a)

            println(ref.value.name)
            ref.value = b
            println(ref.value.name)

            val casSetSuccess = ref.compareAndSet(b, c)
            println(casSetSuccess)
            println(ref.value === c)

            val casSetFail = ref.compareAndSet(b, a)
            println(casSetFail)
            println(ref.value === c)

            val casSwapSuccess = ref.compareAndSwap(c, a)
            println(casSwapSuccess === c)
            println(ref.value === a)

            val casSwapFail = ref.compareAndSwap(b, c)
            println(casSwapFail === a)
            println(ref.value === a)
        }
        """
        let expected =
            "A\nB\nB\nC\ntrue\ntrue\ntrue\ntrue\n" +
            "A\nB\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\n"
        try assertKotlinOutput(source, moduleName: "NativeConcurrentAtomicReferenceOperationsGrouped", expected: expected)
    }

    @Test
    func testCodegenAtomicPureKotlinDerivedOperations() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        @file:Suppress("DEPRECATION_ERROR")
        import kotlin.concurrent.atomics.AtomicInt
        import kotlin.concurrent.atomics.fetchAndIncrement
        import kotlin.concurrent.atomics.fetchAndDecrement
        import kotlin.concurrent.atomics.AtomicLong
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.AtomicLongArray
        import kotlin.native.concurrent.AtomicInt as NativeAtomicInt
        import kotlin.native.concurrent.AtomicLong as NativeAtomicLong
        import kotlin.native.concurrent.getAndIncrement
        import kotlin.native.concurrent.getAndDecrement
        import kotlin.native.concurrent.increment
        import kotlin.native.concurrent.decrement

        fun main() {
            // kotlin.concurrent.atomics.AtomicInt
            val ai = AtomicInt(10)
            println(ai.addAndFetch(5))       // 15
            println(ai.fetchAndIncrement())  // 15
            println(ai.load())               // 16
            println(ai.fetchAndDecrement())  // 16
            println(ai.load())               // 15

            // kotlin.concurrent.atomics.AtomicLong
            val al = AtomicLong(20L)
            println(al.addAndFetch(5L))      // 25
            println(al.fetchAndIncrement())  // 25
            println(al.load())               // 26
            println(al.fetchAndDecrement())  // 26
            println(al.load())               // 25

            // Native concurrent atomics
            val nai = NativeAtomicInt(30)
            println(nai.getAndIncrement())   // 30
            println(nai.getAndDecrement())   // 31
            nai.increment()
            println(nai.value)               // 31
            nai.decrement()
            println(nai.value)               // 30

            val nal = NativeAtomicLong(40L)
            println(nal.getAndIncrement())   // 40
            println(nal.getAndDecrement())   // 41
            println(nal.addAndGet(5))        // 45
            nal.increment()
            println(nal.value)               // 46
            nal.decrement()
            println(nal.value)               // 45

            // Arrays
            val aia = AtomicIntArray(2)
            aia.storeAt(0, 100)
            println(aia.addAndFetchAt(0, 7)) // 107
            println(aia.incrementAndFetchAt(0)) // 108
            println(aia.decrementAndFetchAt(0)) // 107

            val ala = AtomicLongArray(2)
            ala.storeAt(0, 200L)
            println(ala.addAndFetchAt(0, 7L)) // 207
            println(ala.incrementAndFetchAt(0)) // 208
            println(ala.decrementAndFetchAt(0)) // 207
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "AtomicPureKotlinDerivedOps",
            expected:
                """
                15
                15
                16
                16
                15
                25
                25
                26
                26
                25
                30
                31
                31
                30
                40
                41
                45
                46
                45
                107
                108
                107
                207
                208
                207
                """ + "\n"
        )
    }
}
#endif
