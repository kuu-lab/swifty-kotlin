package java.util.concurrent.atomic

import kotlin.internal.KsSymbolName

// Native compatibility for the JDK atomic integer. The JVM uses its platform
// class. Keep the existing compatibility members and runtime-backed storage;
// the compatibility property has ordinary accessors and no backing field.
public class AtomicInteger {
    @KsSymbolName("kk_atomic_int_create")
    public constructor(size: Int)

    @KsSymbolName("__kk_atomic_int_load")
    public external fun load(): Int

    @KsSymbolName("__kk_atomic_int_store")
    public external fun store(value: Int): Unit

    @KsSymbolName("__kk_atomic_int_exchange")
    public external fun exchange(new: Int): Int

    public fun getAndUpdate(transform: (Int) -> Int): Int {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndSet(old, newValue)) return old
        }
    }

    public fun updateAndGet(transform: (Int) -> Int): Int {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndSet(old, newValue)) return newValue
        }
    }

    @KsSymbolName("__kk_atomic_int_load")
    public external fun get(): Int

    @KsSymbolName("__kk_atomic_int_store")
    public external fun set(value: Int): Unit

    @KsSymbolName("__kk_atomic_int_exchange")
    public external fun getAndSet(newValue: Int): Int

    @KsSymbolName("kk_atomic_int_compareAndSet")
    public external fun compareAndSet(expect: Int, update: Int): Boolean

    @KsSymbolName("__kk_atomic_int_compareAndExchange")
    public external fun compareAndExchange(expect: Int, update: Int): Int

    public fun getAndAccumulate(x: Int, accumulator: (Int, Int) -> Int): Int {
        while (true) {
            val old = load()
            val newValue = accumulator(old, x)
            if (compareAndSet(old, newValue)) return old
        }
    }

    public fun accumulateAndGet(x: Int, accumulator: (Int, Int) -> Int): Int {
        while (true) {
            val old = load()
            val newValue = accumulator(old, x)
            if (compareAndSet(old, newValue)) return newValue
        }
    }

    @KsSymbolName("__kk_atomic_int_fetchAndAdd")
    public external fun fetchAndAdd(delta: Int): Int

    @KsSymbolName("__kk_atomic_int_fetchAndAdd")
    public external fun getAndAdd(delta: Int): Int

    @KsSymbolName("__kk_atomic_int_addAndFetch")
    public external fun addAndFetch(delta: Int): Int

    @KsSymbolName("__kk_atomic_int_addAndFetch")
    public external fun addAndGet(delta: Int): Int

    public fun lazySet(newValue: Int): Unit = store(newValue)

    public fun weakCompareAndSet(expect: Int, update: Int): Boolean =
        compareAndSet(expect, update)

    public fun fetchAndUpdate(transform: (Int) -> Int): Int {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndSet(old, newValue)) return old
        }
    }

    @KsSymbolName("__kk_atomic_int_fetchAndIncrement")
    public external fun fetchAndIncrement(): Int

    @KsSymbolName("__kk_atomic_int_fetchAndIncrement")
    public external fun getAndIncrement(): Int

    @KsSymbolName("__kk_atomic_int_fetchAndDecrement")
    public external fun fetchAndDecrement(): Int

    @KsSymbolName("__kk_atomic_int_fetchAndDecrement")
    public external fun getAndDecrement(): Int

    @KsSymbolName("__kk_atomic_int_incrementAndFetch")
    public external fun incrementAndFetch(): Int

    @KsSymbolName("__kk_atomic_int_incrementAndFetch")
    public external fun incrementAndGet(): Int

    @KsSymbolName("__kk_atomic_int_decrementAndFetch")
    public external fun decrementAndFetch(): Int

    @KsSymbolName("__kk_atomic_int_decrementAndFetch")
    public external fun decrementAndGet(): Int

    public var value: Int
        get() = load()
        set(value) {
            store(value)
        }
}
