@file:kotlin.jvm.JvmName("CharsKt")

package kotlin.text

@SinceKotlin("1.5")
public fun Char.uppercase(locale: java.util.Locale): String = toString().uppercase(locale)

@SinceKotlin("1.5")
public fun Char.lowercase(locale: java.util.Locale): String = toString().lowercase(locale)

@SinceKotlin("1.5")
public fun Char.titlecase(locale: java.util.Locale): String {
    val localized = uppercase(locale)
    if (localized.length > 1) {
        if (this == '\u0149') return localized
        return localized[0].toString() + localized.substring(1).lowercase()
    }
    if (localized != uppercase()) return localized
    return titlecase()
}
