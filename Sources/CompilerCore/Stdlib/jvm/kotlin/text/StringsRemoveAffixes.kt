@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

private fun CharSequence.matchesAffix(affix: CharSequence, startIndex: Int, count: Int): Boolean {
    if (startIndex < 0 || startIndex > length - count || count > affix.length) return false
    var i = 0
    while (i < count) {
        if (this[startIndex + i] != affix[i]) return false
        i++
    }
    return true
}

private fun CharSequence.hasPrefix(prefix: CharSequence): Boolean = matchesAffix(prefix, 0, prefix.length)

private fun CharSequence.hasSuffix(suffix: CharSequence): Boolean =
    matchesAffix(suffix, length - suffix.length, suffix.length)

public fun String.removePrefix(prefix: CharSequence): String =
    if (hasPrefix(prefix)) substring(prefix.length) else this

public fun CharSequence.removePrefix(prefix: CharSequence): CharSequence =
    if (hasPrefix(prefix)) subSequence(prefix.length, length) else subSequence(0, length)

public fun String.removeSuffix(suffix: CharSequence): String =
    if (hasSuffix(suffix)) substring(0, length - suffix.length) else this

public fun CharSequence.removeSuffix(suffix: CharSequence): CharSequence =
    if (hasSuffix(suffix)) subSequence(0, length - suffix.length) else subSequence(0, length)

public fun String.removeSurrounding(prefix: CharSequence, suffix: CharSequence): String =
    if (length >= prefix.length + suffix.length && hasPrefix(prefix) && hasSuffix(suffix)) {
        substring(prefix.length, length - suffix.length)
    } else {
        this
    }

public fun CharSequence.removeSurrounding(prefix: CharSequence, suffix: CharSequence): CharSequence =
    if (length >= prefix.length + suffix.length && hasPrefix(prefix) && hasSuffix(suffix)) {
        subSequence(prefix.length, length - suffix.length)
    } else {
        subSequence(0, length)
    }

public fun String.removeSurrounding(delimiter: CharSequence): String =
    removeSurrounding(delimiter, delimiter)

public fun CharSequence.removeSurrounding(delimiter: CharSequence): CharSequence =
    removeSurrounding(delimiter, delimiter)
