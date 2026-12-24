@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.startsWith(char: Char, ignoreCase: Boolean = false): Boolean =
    length > 0 && this[0].equals(char, ignoreCase)

public fun CharSequence.endsWith(char: Char, ignoreCase: Boolean = false): Boolean =
    length > 0 && this[length - 1].equals(char, ignoreCase)
