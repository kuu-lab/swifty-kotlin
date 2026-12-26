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
