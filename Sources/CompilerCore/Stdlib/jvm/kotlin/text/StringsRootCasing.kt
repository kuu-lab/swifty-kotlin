@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

@kotlin.internal.InlineOnly
public inline fun String.uppercase(): String = (this as java.lang.String).toUpperCase(java.util.Locale.ROOT)

@kotlin.internal.InlineOnly
public inline fun String.lowercase(): String = (this as java.lang.String).toLowerCase(java.util.Locale.ROOT)

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun String.uppercase(locale: java.util.Locale): String = (this as java.lang.String).toUpperCase(locale)

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
public inline fun String.lowercase(locale: java.util.Locale): String = (this as java.lang.String).toLowerCase(locale)
