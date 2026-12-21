@file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

package kotlin.concurrent.atomics

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_atomic_int_array_exchange")
private external fun __kkExchangeAt(array: AtomicIntArray, index: Int, newValue: Int): Int

@KsSymbolName("kk_atomic_int_array_size")
private external fun __kkSize(array: AtomicIntArray): Int

@KsSymbolName("__kk_atomic_int_array_load")
private external fun __kkLoadAt(array: AtomicIntArray, index: Int): Int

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

    public val size: Int
        get() = __kkSize(this)

    public fun loadAt(index: Int): Int {
        val length = this.size
        if (index < 0 || index >= length) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $length")
        }
        return __kkLoadAt(this, index)
    }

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
}
