@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_atomic_int_array_exchange")
private external fun __kkExchangeAt(array: AtomicIntArray, index: Int, newValue: Int): Int

@KsSymbolName("kk_atomic_int_array_size")
private external fun __kkSize(array: AtomicIntArray): Int

@KsSymbolName("__kk_atomic_int_array_load")
private external fun __kkLoadAt(array: AtomicIntArray, index: Int): Int

@KsSymbolName("__kk_atomic_int_array_store")
private external fun __kkStoreAt(array: AtomicIntArray, index: Int, value: Int): Int

@KsSymbolName("__kk_atomic_int_array_fetchAndAdd")
private external fun __kkFetchAndAddAt(array: AtomicIntArray, index: Int, delta: Int): Int

@SinceKotlin("2.1")
@ExperimentalAtomicApi
public class AtomicIntArray private constructor() {
    public fun exchangeAt(index: Int, newValue: Int): Int {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkExchangeAt(this, index, newValue)
    }

    public fun fetchAndAddAt(index: Int, delta: Int): Int {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkFetchAndAddAt(this, index, delta)
    }

    public fun addAndFetchAt(index: Int, delta: Int): Int =
        this.fetchAndAddAt(index, delta) + delta

    public val size: Int
        get() = __kkSize(this)

    public fun loadAt(index: Int): Int {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkLoadAt(this, index)
    }

    public fun storeAt(index: Int, newValue: Int): Unit {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        __kkStoreAt(this, index, newValue)
    }

    public fun fetchAndIncrementAt(index: Int): Int = fetchAndAddAt(index, 1)
    public fun incrementAndFetchAt(index: Int): Int = addAndFetchAt(index, 1)
    public fun fetchAndDecrementAt(index: Int): Int = fetchAndAddAt(index, -1)
    public fun decrementAndFetchAt(index: Int): Int = addAndFetchAt(index, -1)

    public override fun toString(): String {
        val builder = StringBuilder()
        builder.append("[")
        var index = 0
        while (index < size) {
            if (index > 0) {
                builder.append(", ")
            }
            builder.append(loadAt(index))
            index++
        }
        builder.append("]")
        return builder.toString()
    }

    public fun compareAndExchangeAt(index: Int, expectedValue: Int, newValue: Int): Int {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkCompareAndExchangeAt(this, index, expectedValue, newValue)
    }

    public fun compareAndSetAt(index: Int, expectedValue: Int, newValue: Int): Boolean =
        this.compareAndExchangeAt(index, expectedValue, newValue) == expectedValue
}

@KsSymbolName("__kk_atomic_int_array_compareAndExchange")
private external fun __kkCompareAndExchangeAt(array: AtomicIntArray, index: Int, expectedValue: Int, newValue: Int): Int
