@file:kotlin.jvm.JvmName("CharsKt")

package kotlin.text

@SinceKotlin("1.5")
public fun Char.uppercase(locale: java.util.Locale): String = toString().uppercase(locale)

@SinceKotlin("1.5")
public fun Char.lowercase(locale: java.util.Locale): String = toString().lowercase(locale)
