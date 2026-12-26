@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

import kotlin.jvm.internal.__jvmSubstring

private fun containsChar(chars: CharArray, char: Char): Boolean {
    for (candidate in chars) if (candidate == char) return true
    return false
}
public fun String.trim(vararg chars: Char): String {
    var start = 0
    var end = this.length
    while (start < end && containsChar(chars, this[start])) start++
    while (end > start && containsChar(chars, this[end - 1])) end--
    return __jvmSubstring(this, start, end)
}
public fun String.trimStart(vararg chars: Char): String {
    var start = 0
    while (start < this.length && containsChar(chars, this[start])) start++
    return __jvmSubstring(this, start, this.length)
}
public fun String.trimEnd(vararg chars: Char): String {
    var end = this.length
    while (end > 0 && containsChar(chars, this[end - 1])) end--
    return __jvmSubstring(this, 0, end)
}

public fun CharSequence.trim(vararg chars: Char): CharSequence = trim { containsChar(chars, it) }

public fun CharSequence.trimStart(vararg chars: Char): CharSequence = trimStart { containsChar(chars, it) }

public fun CharSequence.trimEnd(vararg chars: Char): CharSequence = trimEnd { containsChar(chars, it) }
