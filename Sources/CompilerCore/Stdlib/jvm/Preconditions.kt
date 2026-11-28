@file:kotlin.jvm.JvmName("PreconditionsKt")
package kotlin

@kotlin.internal.InlineOnly
public inline fun assert(value: Boolean): Unit {
    if (!__kk_assertions_enabled()) return
    if (!value) throw AssertionError("Assertion failed")
}

@kotlin.internal.InlineOnly
public inline fun assert(value: Boolean, lazyMessage: () -> Any): Unit {
    if (!__kk_assertions_enabled()) return
    if (!value) throw AssertionError(lazyMessage().toString())
}
