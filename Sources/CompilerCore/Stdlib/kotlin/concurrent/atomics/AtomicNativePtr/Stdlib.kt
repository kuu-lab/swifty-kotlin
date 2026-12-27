@file:OptIn(
    kotlin.concurrent.atomics.ExperimentalAtomicApi::class,
    kotlinx.cinterop.ExperimentalForeignApi::class
)

package kotlin.concurrent.atomics

import kotlinx.cinterop.NativePtr
import kotlin.concurrent.Volatile

@SinceKotlin("2.1")
@ExperimentalAtomicApi
public class AtomicNativePtr(value: NativePtr) {
    @Volatile
    public var value: NativePtr = value

    public fun load(): NativePtr = this.value

    public fun store(newValue: NativePtr): Unit {
        this.value = newValue
    }

    public fun exchange(newValue: NativePtr): NativePtr {
        val oldValue = this.value
        this.value = newValue
        return oldValue
    }

    public fun getAndSet(newValue: NativePtr): NativePtr = exchange(newValue)

    public fun compareAndExchange(expectedValue: NativePtr, newValue: NativePtr): NativePtr {
        val oldValue = this.value
        if (oldValue == expectedValue) {
            this.value = newValue
        }
        return oldValue
    }

    public fun compareAndSet(expectedValue: NativePtr, newValue: NativePtr): Boolean {
        val oldValue = this.value
        if (oldValue == expectedValue) {
            this.value = newValue
            return true
        }
        return false
    }

    public override fun toString(): String = this.value.toString()
}
