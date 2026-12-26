@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_atomic_long_array_store")
private external fun __kkStoreAt(array: AtomicLongArray, index: Int, value: Long): Long

@KsSymbolName("kk_atomic_long_array_size")
private external fun __kkSize(array: AtomicLongArray): Int

@KsSymbolName("__kk_atomic_long_array_load")
private external fun __kkLoadAt(array: AtomicLongArray, index: Int): Long

@KsSymbolName("__kk_atomic_long_array_exchange")
private external fun __kkExchangeAt(array: AtomicLongArray, index: Int, newValue: Long): Long

@KsSymbolName("__kk_atomic_long_array_fetchAndAdd")
private external fun __kkFetchAndAddAt(array: AtomicLongArray, index: Int, delta: Long): Long

@SinceKotlin("2.1")
@ExperimentalAtomicApi
public class AtomicLongArray private constructor() {
    public val size: Int
        get() = __kkSize(this)

    public fun storeAt(index: Int, newValue: Long): Unit {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        __kkStoreAt(this, index, newValue)
    }

    public fun loadAt(index: Int): Long {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkLoadAt(this, index)
    }

    public fun exchangeAt(index: Int, newValue: Long): Long {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkExchangeAt(this, index, newValue)
    }

    public fun fetchAndAddAt(index: Int, delta: Long): Long =
        __kkFetchAndAddChecked(index, delta)

    internal fun __kkFetchAndAddChecked(index: Int, delta: Long): Long {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkFetchAndAddAt(this, index, delta)
    }

    public fun addAndFetchAt(index: Int, delta: Long): Long =
        __kkFetchAndAddChecked(index, delta) + delta

    public fun fetchAndIncrementAt(index: Int): Long = fetchAndAddAt(index, 1L)
    public fun incrementAndFetchAt(index: Int): Long = addAndFetchAt(index, 1L)
    public fun fetchAndDecrementAt(index: Int): Long = fetchAndAddAt(index, -1L)
    public fun decrementAndFetchAt(index: Int): Long = addAndFetchAt(index, -1L)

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

    public fun compareAndExchangeAt(index: Int, expectedValue: Long, newValue: Long): Long {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkCompareAndExchangeAt(this, index, expectedValue, newValue)
    }
    public fun compareAndSetAt(index: Int, expectedValue: Long, newValue: Long): Boolean =
        this.compareAndExchangeAt(index, expectedValue, newValue) == expectedValue

}

@KsSymbolName("__kk_atomic_long_array_compareAndExchange")
private external fun __kkCompareAndExchangeAt(
    array: AtomicLongArray, index: Int, expectedValue: Long, newValue: Long
): Long
