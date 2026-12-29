@file:OptIn(kotlin.ExperimentalStdlibApi::class)

package kotlin.concurrent

import kotlin.internal.KsSymbolName

@SinceKotlin("1.9")
@ExperimentalStdlibApi
public class AtomicLongArray private constructor() {
    public val size: Int
        get() = __kkAtomicLongArraySize(this)

    public fun loadAt(index: Int): Long {
        checkIndex(index)
        return __kk_load(index)
    }

    public fun storeAt(index: Int, value: Long): Unit {
        checkIndex(index)
        __kk_store(index, value)
    }

    public operator fun get(index: Int): Long = loadAt(index)

    public operator fun set(index: Int, value: Long): Unit = storeAt(index, value)

    public fun exchangeAt(index: Int, newValue: Long): Long {
        checkIndex(index)
        return __kk_exchange(index, newValue)
    }

    public fun compareAndSetAt(index: Int, expectedValue: Long, update: Long): Boolean {
        checkIndex(index)
        return __kk_compareAndExchange(index, expectedValue, update) == expectedValue
    }

    public fun compareAndExchangeAt(index: Int, expectedValue: Long, update: Long): Long {
        checkIndex(index)
        return __kk_compareAndExchange(index, expectedValue, update)
    }

    public fun fetchAndAddAt(index: Int, delta: Long): Long {
        checkIndex(index)
        return __kk_fetchAndAdd(index, delta)
    }

    public fun addAndFetchAt(index: Int, delta: Long): Long =
        fetchAndAddAt(index, delta) + delta

    public fun fetchAndIncrementAt(index: Int): Long = fetchAndAddAt(index, 1L)

    public fun incrementAndFetchAt(index: Int): Long = addAndFetchAt(index, 1L)

    public fun fetchAndDecrementAt(index: Int): Long = fetchAndAddAt(index, -1L)

    public fun decrementAndFetchAt(index: Int): Long = addAndFetchAt(index, -1L)

    public fun compareAndExchange(index: Int, expectedValue: Long, newValue: Long): Long =
        compareAndExchangeAt(index, expectedValue, newValue)

    public fun compareAndSet(index: Int, expectedValue: Long, newValue: Long): Boolean =
        compareAndExchangeAt(index, expectedValue, newValue) == expectedValue

    public val length: Int
        get() = size

    public override fun toString(): String {
        val builder = StringBuilder()
        builder.append("[")
        var index = 0
        while (index < size) {
            if (index > 0) builder.append(", ")
            builder.append(loadAt(index))
            index++
        }
        builder.append("]")
        return builder.toString()
    }
}

@KsSymbolName("kk_atomic_long_array_size")
private external fun __kkAtomicLongArraySize(array: AtomicLongArray): Int

@KsSymbolName("__kk_atomic_long_array_load")
private external fun AtomicLongArray.__kk_load(index: Int): Long

@KsSymbolName("__kk_atomic_long_array_store")
private external fun AtomicLongArray.__kk_store(index: Int, value: Long): Long

@KsSymbolName("__kk_atomic_long_array_exchange")
private external fun AtomicLongArray.__kk_exchange(index: Int, newValue: Long): Long

@KsSymbolName("__kk_atomic_long_array_compareAndExchange")
private external fun AtomicLongArray.__kk_compareAndExchange(index: Int, expectedValue: Long, update: Long): Long

@KsSymbolName("__kk_atomic_long_array_fetchAndAdd")
private external fun AtomicLongArray.__kk_fetchAndAdd(index: Int, delta: Long): Long

private fun AtomicLongArray.checkIndex(index: Int) {
    val size = this.size
    if (index < 0 || index >= size) {
        throw IndexOutOfBoundsException("Index $index out of bounds for length $size")
    }
}

public fun AtomicLongArray.loadAt(index: Int): Long {
    checkIndex(index)
    return __kk_load(index)
}

public fun AtomicLongArray.storeAt(index: Int, value: Long): Unit {
    checkIndex(index)
    __kk_store(index, value)
}

public operator fun AtomicLongArray.get(index: Int): Long = loadAt(index)

public operator fun AtomicLongArray.set(index: Int, value: Long): Unit = storeAt(index, value)

public fun AtomicLongArray.exchangeAt(index: Int, newValue: Long): Long {
    checkIndex(index)
    return __kk_exchange(index, newValue)
}

public fun AtomicLongArray.compareAndSetAt(index: Int, expectedValue: Long, update: Long): Boolean {
    checkIndex(index)
    return __kk_compareAndExchange(index, expectedValue, update) == expectedValue
}

public fun AtomicLongArray.compareAndExchangeAt(index: Int, expectedValue: Long, update: Long): Long {
    checkIndex(index)
    return __kk_compareAndExchange(index, expectedValue, update)
}

public fun AtomicLongArray.fetchAndAddAt(index: Int, delta: Long): Long {
    checkIndex(index)
    return __kk_fetchAndAdd(index, delta)
}

public fun AtomicLongArray.addAndFetchAt(index: Int, delta: Long): Long =
    fetchAndAddAt(index, delta) + delta

public fun AtomicLongArray.fetchAndIncrementAt(index: Int): Long = fetchAndAddAt(index, 1L)

public fun AtomicLongArray.incrementAndFetchAt(index: Int): Long = addAndFetchAt(index, 1L)

public fun AtomicLongArray.fetchAndDecrementAt(index: Int): Long = fetchAndAddAt(index, -1L)

public fun AtomicLongArray.decrementAndFetchAt(index: Int): Long = addAndFetchAt(index, -1L)
