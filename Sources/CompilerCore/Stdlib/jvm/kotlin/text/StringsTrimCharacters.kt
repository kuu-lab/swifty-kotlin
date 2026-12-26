@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

private fun containsChar(chars: CharArray, char: Char): Boolean {
    for (candidate in chars) if (candidate == char) return true
    return false
}
public fun String.trim(vararg chars: Char): String = trim { containsChar(chars, it) }
public fun String.trimStart(vararg chars: Char): String = trimStart { containsChar(chars, it) }
public fun String.trimEnd(vararg chars: Char): String = trimEnd { containsChar(chars, it) }

public fun CharSequence.trim(vararg chars: Char): CharSequence = trim { containsChar(chars, it) }

public fun CharSequence.trimStart(vararg chars: Char): CharSequence = trimStart { containsChar(chars, it) }

public fun CharSequence.trimEnd(vararg chars: Char): CharSequence = trimEnd { containsChar(chars, it) }
