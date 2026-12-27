@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.replaceRange(startIndex: Int, endIndex: Int, replacement: CharSequence): CharSequence {
    if (endIndex < startIndex) throw IndexOutOfBoundsException("End index ($endIndex) is less than start index ($startIndex).")
    val result = StringBuilder()
    result.append(this, 0, startIndex)
    result.append(replacement)
    result.append(this, endIndex, length)
    return result
}

@kotlin.internal.InlineOnly
public inline fun String.replaceRange(startIndex: Int, endIndex: Int, replacement: CharSequence): String =
    (this as CharSequence).replaceRange(startIndex, endIndex, replacement).toString()

public fun CharSequence.replaceRange(range: IntRange, replacement: CharSequence): CharSequence =
    replaceRange(range.first, range.last + 1, replacement)

@kotlin.internal.InlineOnly
public inline fun String.replaceRange(range: IntRange, replacement: CharSequence): String =
    (this as CharSequence).replaceRange(range, replacement).toString()

public fun CharSequence.removeRange(startIndex: Int, endIndex: Int): CharSequence {
    if (endIndex < startIndex) throw IndexOutOfBoundsException("End index ($endIndex) is less than start index ($startIndex).")
    if (endIndex == startIndex) return subSequence(0, length)
    val result = StringBuilder(length - (endIndex - startIndex))
    result.append(this, 0, startIndex)
    result.append(this, endIndex, length)
    return result
}

@kotlin.internal.InlineOnly
public inline fun String.removeRange(startIndex: Int, endIndex: Int): String =
    (this as CharSequence).removeRange(startIndex, endIndex).toString()

public fun CharSequence.removeRange(range: IntRange): CharSequence = removeRange(range.first, range.last + 1)

@kotlin.internal.InlineOnly
public inline fun String.removeRange(range: IntRange): String =
    (this as CharSequence).removeRange(range).toString()
