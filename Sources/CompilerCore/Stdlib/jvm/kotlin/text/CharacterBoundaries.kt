@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.startsWith(char: Char, ignoreCase: Boolean = false): Boolean =
    length > 0 && this[0].equals(char, ignoreCase)

public fun CharSequence.endsWith(char: Char, ignoreCase: Boolean = false): Boolean =
    length > 0 && this[length - 1].equals(char, ignoreCase)

private fun CharSequence.matchesPrefixAt(prefix: CharSequence, startIndex: Int, count: Int, ignoreCase: Boolean): Boolean {
    if (startIndex < 0 || startIndex > length - count || 0 > prefix.length - count) return false
    var index = 0
    while (index < count) {
        if (!this[startIndex + index].equals(prefix[index], ignoreCase)) return false
        index++
    }
    return true
}

public fun CharSequence.startsWith(prefix: CharSequence, ignoreCase: Boolean = false): Boolean {
    if (!ignoreCase && this is String && prefix is String) return this.startsWith(prefix)
    return matchesPrefixAt(prefix, 0, prefix.length, ignoreCase)
}

public fun CharSequence.startsWith(prefix: CharSequence, startIndex: Int, ignoreCase: Boolean = false): Boolean {
    if (!ignoreCase && this is String && prefix is String) return this.startsWith(prefix, startIndex)
    return matchesPrefixAt(prefix, startIndex, prefix.length, ignoreCase)
}
