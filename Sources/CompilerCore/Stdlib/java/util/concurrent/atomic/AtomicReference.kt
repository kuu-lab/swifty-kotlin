package java.util.concurrent.atomic

import kotlin.internal.KsPlatformType
import kotlin.internal.KsSymbolName

// Native compatibility for the JDK reference atomic. The JVM uses its
// platform class. Keep the historical Native constructor/argument names and
// runtime handle ABI. Java T is flexible at value uses, unlike the Kotlin
// concurrent AtomicReference<T> declarations.
public class AtomicReference<T> {
    @KsSymbolName("kk_atomic_ref_create")
    public constructor(size: @KsPlatformType T)

    @KsSymbolName("__kk_atomic_ref_load")
    public external fun load(): @KsPlatformType T

    @KsSymbolName("__kk_atomic_ref_store")
    public external fun store(value: @KsPlatformType T): Unit

    @KsSymbolName("__kk_atomic_ref_exchange")
    public external fun exchange(new: @KsPlatformType T): @KsPlatformType T

    @KsSymbolName("__kk_atomic_ref_load")
    public external fun get(): @KsPlatformType T

    @KsSymbolName("__kk_atomic_ref_store")
    public external fun set(value: @KsPlatformType T): Unit

    @KsSymbolName("__kk_atomic_ref_exchange")
    public external fun getAndSet(newValue: @KsPlatformType T): @KsPlatformType T

    @KsSymbolName("__kk_atomic_ref_compareAndExchange")
    public external fun compareAndExchange(
        expect: @KsPlatformType T,
        update: @KsPlatformType T
    ): @KsPlatformType T

    public fun compareAndSet(expectedValue: @KsPlatformType T, newValue: @KsPlatformType T): Boolean =
        compareAndExchange(expectedValue, newValue) === expectedValue

    public fun weakCompareAndSet(expect: @KsPlatformType T, update: @KsPlatformType T): Boolean =
        compareAndSet(expect, update)

    public fun lazySet(newValue: @KsPlatformType T): Unit = store(newValue)

    public fun getAndUpdate(transform: (@KsPlatformType T) -> @KsPlatformType T): @KsPlatformType T {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndSet(old, newValue)) return old
        }
    }

    public fun updateAndGet(transform: (@KsPlatformType T) -> @KsPlatformType T): @KsPlatformType T {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndSet(old, newValue)) return newValue
        }
    }

    public fun getAndAccumulate(x: @KsPlatformType T, accumulator: (@KsPlatformType T, @KsPlatformType T) -> @KsPlatformType T): @KsPlatformType T {
        while (true) {
            val old = load()
            val newValue = accumulator(old, x)
            if (compareAndSet(old, newValue)) return old
        }
    }

    public fun accumulateAndGet(x: @KsPlatformType T, accumulator: (@KsPlatformType T, @KsPlatformType T) -> @KsPlatformType T): @KsPlatformType T {
        while (true) {
            val old = load()
            val newValue = accumulator(old, x)
            if (compareAndSet(old, newValue)) return newValue
        }
    }

    public var value: @KsPlatformType T
        get() = load()
        set(value) {
            store(value)
        }
}


// Preserve explicitly imported compatibility aliases. Ordinary member calls
// are authoritative; retain the historical Kotlin T signatures for explicitly
// imported aliases and forward each to exactly one flexible Java member.
public fun <T> AtomicReference<T>.compareAndSet(expectedValue: T, newValue: T): Boolean =
    this.compareAndSet(expectedValue, newValue)

public fun <T> AtomicReference<T>.weakCompareAndSet(expect: T, update: T): Boolean =
    this.weakCompareAndSet(expect, update)

public fun <T> AtomicReference<T>.lazySet(newValue: T): Unit = this.lazySet(newValue)

public fun <T> AtomicReference<T>.getAndUpdate(transform: (T) -> T): T =
    this.getAndUpdate(transform)

public fun <T> AtomicReference<T>.updateAndGet(transform: (T) -> T): T =
    this.updateAndGet(transform)

public fun <T> AtomicReference<T>.getAndAccumulate(x: T, accumulator: (T, T) -> T): T =
    this.getAndAccumulate(x, accumulator)

public fun <T> AtomicReference<T>.accumulateAndGet(x: T, accumulator: (T, T) -> T): T =
    this.accumulateAndGet(x, accumulator)
