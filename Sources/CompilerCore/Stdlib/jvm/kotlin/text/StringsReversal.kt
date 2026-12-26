@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.reversed(): CharSequence = StringBuilder(this).reverse()

// The stock JVM runtime exposes only the CharSequence descriptor publicly.
// Keep String's Kotlin body inline for callers while retaining the owned JVM export.
@kotlin.internal.InlineOnly
public inline fun String.reversed(): String = (this as CharSequence).reversed().toString()
