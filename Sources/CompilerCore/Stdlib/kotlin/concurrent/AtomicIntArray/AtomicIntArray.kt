@file:OptIn(kotlin.ExperimentalStdlibApi::class)

package kotlin.concurrent

import kotlin.internal.KsSymbolName

@SinceKotlin("1.9")
@ExperimentalStdlibApi
public class AtomicIntArray private constructor() {
    public val size: Int
        get() = __kkAtomicIntArraySize(this)

    public fun loadAt(index: Int): Int {
        checkIndex(index)
        return __kk_load(index)
    }

    public fun storeAt(index: Int, value: Int): Unit {
        checkIndex(index)
        __kk_store(index, value)
    }

    public operator fun get(index: Int): Int = loadAt(index)

    public operator fun set(index: Int, value: Int): Unit = storeAt(index, value)

    public fun exchangeAt(index: Int, newValue: Int): Int {
        checkIndex(index)
        return __kk_exchange(index, newValue)
    }

    public fun compareAndSetAt(index: Int, expectedValue: Int, update: Int): Boolean {
        checkIndex(index)
        return __kk_compareAndExchange(index, expectedValue, update) == expectedValue
    }

    public fun compareAndExchangeAt(index: Int, expectedValue: Int, update: Int): Int {
        checkIndex(index)
        return __kk_compareAndExchange(index, expectedValue, update)
    }

    public fun fetchAndAddAt(index: Int, delta: Int): Int {
        checkIndex(index)
        return __kk_fetchAndAdd(index, delta)
    }

    public fun addAndFetchAt(index: Int, delta: Int): Int =
        fetchAndAddAt(index, delta) + delta

    public fun fetchAndIncrementAt(index: Int): Int = fetchAndAddAt(index, 1)

    public fun incrementAndFetchAt(index: Int): Int = addAndFetchAt(index, 1)

    public fun fetchAndDecrementAt(index: Int): Int = fetchAndAddAt(index, -1)

    public fun decrementAndFetchAt(index: Int): Int = addAndFetchAt(index, -1)

    public fun compareAndExchange(index: Int, expectedValue: Int, newValue: Int): Int =
        compareAndExchangeAt(index, expectedValue, newValue)

    public fun compareAndSet(index: Int, expectedValue: Int, newValue: Int): Boolean =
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

@KsSymbolName("kk_atomic_int_array_size")
private external fun __kkAtomicIntArraySize(array: AtomicIntArray): Int

@KsSymbolName("__kk_atomic_int_array_load")
private external fun AtomicIntArray.__kk_load(index: Int): Int

@KsSymbolName("__kk_atomic_int_array_store")
private external fun AtomicIntArray.__kk_store(index: Int, value: Int): Int

@KsSymbolName("__kk_atomic_int_array_exchange")
private external fun AtomicIntArray.__kk_exchange(index: Int, newValue: Int): Int

@KsSymbolName("__kk_atomic_int_array_compareAndExchange")
private external fun AtomicIntArray.__kk_compareAndExchange(index: Int, expectedValue: Int, update: Int): Int

@KsSymbolName("__kk_atomic_int_array_fetchAndAdd")
private external fun AtomicIntArray.__kk_fetchAndAdd(index: Int, delta: Int): Int

private fun AtomicIntArray.checkIndex(index: Int) {
    val size = this.size
    if (index < 0 || index >= size) {
        throw IndexOutOfBoundsException("Index $index out of bounds for length $size")
    }
}

public fun AtomicIntArray.loadAt(index: Int): Int {
    checkIndex(index)
    return __kk_load(index)
}

public fun AtomicIntArray.storeAt(index: Int, value: Int): Unit {
    checkIndex(index)
    __kk_store(index, value)
}

public operator fun AtomicIntArray.get(index: Int): Int = loadAt(index)

public operator fun AtomicIntArray.set(index: Int, value: Int): Unit = storeAt(index, value)

public fun AtomicIntArray.exchangeAt(index: Int, newValue: Int): Int {
    checkIndex(index)
    return __kk_exchange(index, newValue)
}

public fun AtomicIntArray.compareAndSetAt(index: Int, expectedValue: Int, update: Int): Boolean {
    checkIndex(index)
    return __kk_compareAndExchange(index, expectedValue, update) == expectedValue
}

public fun AtomicIntArray.compareAndExchangeAt(index: Int, expectedValue: Int, update: Int): Int {
    checkIndex(index)
    return __kk_compareAndExchange(index, expectedValue, update)
}

public fun AtomicIntArray.fetchAndAddAt(index: Int, delta: Int): Int {
    checkIndex(index)
    return __kk_fetchAndAdd(index, delta)
}

public fun AtomicIntArray.addAndFetchAt(index: Int, delta: Int): Int =
    fetchAndAddAt(index, delta) + delta

public fun AtomicIntArray.fetchAndIncrementAt(index: Int): Int = fetchAndAddAt(index, 1)

public fun AtomicIntArray.incrementAndFetchAt(index: Int): Int = addAndFetchAt(index, 1)

public fun AtomicIntArray.fetchAndDecrementAt(index: Int): Int = fetchAndAddAt(index, -1)

public fun AtomicIntArray.decrementAndFetchAt(index: Int): Int = addAndFetchAt(index, -1)
