package java.util.concurrent.atomic

import kotlin.internal.KsSymbolName

// Native compatibility for the JDK atomic long. The JVM uses its platform
// class. Keep the existing compatibility members and runtime-backed storage;
// the compatibility property has ordinary accessors and no backing field.
public class AtomicLong {
    @KsSymbolName("kk_atomic_long_create")
    public constructor(size: Long)

    @KsSymbolName("__kk_atomic_long_load")
    public external fun load(): Long

    @KsSymbolName("__kk_atomic_long_store")
    public external fun store(value: Long): Unit

    @KsSymbolName("__kk_atomic_long_exchange")
    public external fun exchange(new: Long): Long

    public fun getAndUpdate(transform: (Long) -> Long): Long {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndSet(old, newValue)) return old
        }
    }

    public fun updateAndGet(transform: (Long) -> Long): Long {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndSet(old, newValue)) return newValue
        }
    }

    @KsSymbolName("__kk_atomic_long_load")
    public external fun get(): Long

    @KsSymbolName("__kk_atomic_long_store")
    public external fun set(value: Long): Unit

    @KsSymbolName("__kk_atomic_long_exchange")
    public external fun getAndSet(newValue: Long): Long

    @KsSymbolName("kk_atomic_long_compareAndSet")
    public external fun compareAndSet(expect: Long, update: Long): Boolean

    @KsSymbolName("__kk_atomic_long_compareAndExchange")
    public external fun compareAndExchange(expect: Long, update: Long): Long

    public fun getAndAccumulate(x: Long, accumulator: (Long, Long) -> Long): Long {
        while (true) {
            val old = load()
            val newValue = accumulator(old, x)
            if (compareAndSet(old, newValue)) return old
        }
    }

    public fun accumulateAndGet(x: Long, accumulator: (Long, Long) -> Long): Long {
        while (true) {
            val old = load()
            val newValue = accumulator(old, x)
            if (compareAndSet(old, newValue)) return newValue
        }
    }

    @KsSymbolName("__kk_atomic_long_fetchAndAdd")
    public external fun fetchAndAdd(delta: Long): Long

    @KsSymbolName("__kk_atomic_long_fetchAndAdd")
    public external fun getAndAdd(delta: Long): Long

    @KsSymbolName("__kk_atomic_long_addAndFetch")
    public external fun addAndFetch(delta: Long): Long

    @KsSymbolName("__kk_atomic_long_addAndFetch")
    public external fun addAndGet(delta: Long): Long

    public fun lazySet(newValue: Long): Unit = store(newValue)

    public fun weakCompareAndSet(expect: Long, update: Long): Boolean =
        compareAndSet(expect, update)

    @KsSymbolName("__kk_atomic_long_fetchAndIncrement")
    public external fun fetchAndIncrement(): Long

    @KsSymbolName("__kk_atomic_long_fetchAndIncrement")
    public external fun getAndIncrement(): Long

    @KsSymbolName("__kk_atomic_long_fetchAndDecrement")
    public external fun fetchAndDecrement(): Long

    @KsSymbolName("__kk_atomic_long_fetchAndDecrement")
    public external fun getAndDecrement(): Long

    @KsSymbolName("__kk_atomic_long_incrementAndFetch")
    public external fun incrementAndFetch(): Long

    @KsSymbolName("__kk_atomic_long_incrementAndFetch")
    public external fun incrementAndGet(): Long

    @KsSymbolName("__kk_atomic_long_decrementAndFetch")
    public external fun decrementAndFetch(): Long

    @KsSymbolName("__kk_atomic_long_decrementAndFetch")
    public external fun decrementAndGet(): Long

    public var value: Long
        get() = load()
        set(value) {
            store(value)
        }
}
