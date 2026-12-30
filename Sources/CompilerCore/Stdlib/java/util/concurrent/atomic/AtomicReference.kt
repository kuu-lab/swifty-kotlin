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

    public var value: @KsPlatformType T
        get() = load()
        set(value) {
            store(value)
        }
}
