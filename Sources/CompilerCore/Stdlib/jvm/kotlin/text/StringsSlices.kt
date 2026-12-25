@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

import kotlin.jvm.internal.__jvmSubstring

private fun checkCount(n: Int) {
    if (n < 0) throw IllegalArgumentException("Requested character count $n is less than zero.")
}
public fun String.take(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, 0, if (n < this.length) n else this.length)
}
public fun String.takeLast(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, if (n < this.length) this.length - n else 0, this.length)
}
public fun String.drop(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, if (n < this.length) n else this.length, this.length)
}
public fun String.dropLast(n: Int): String {
    checkCount(n)
    return __jvmSubstring(this, 0, if (n < this.length) this.length - n else 0)
}

public fun String.slice(indices: IntRange): String {
    if (indices.isEmpty()) return ""
    return __jvmSubstring(this, indices.start, indices.endInclusive + 1)
}
public fun String.substring(range: IntRange): String = __jvmSubstring(this, range.start, range.endInclusive + 1)
public fun CharSequence.slice(indices: Iterable<Int>): CharSequence {
    val result = StringBuilder()
    for (index in indices) {
        result.append(this[index])
    }
    return result.toString()
}

public fun CharSequence.take(n: Int): CharSequence {
    checkCount(n)
    val size = length
    return subSequence(0, if (n < size) n else size)
}

public fun CharSequence.takeLast(n: Int): CharSequence {
    checkCount(n)
    val size = length
    return subSequence(size - (if (n < size) n else size), size)
}

public fun CharSequence.drop(n: Int): CharSequence {
    checkCount(n)
    val size = length
    return subSequence(if (n < size) n else size, length)
}

public fun CharSequence.dropLast(n: Int): CharSequence {
    checkCount(n)
    val remaining = length - n
    return take(if (remaining > 0) remaining else 0)
}
