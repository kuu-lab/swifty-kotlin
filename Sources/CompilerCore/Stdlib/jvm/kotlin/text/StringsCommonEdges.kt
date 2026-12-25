@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.hasSurrogatePairAt(index: Int): Boolean {
    return index >= 0 && index <= length - 2 && this[index].isHighSurrogate() && this[index + 1].isLowSurrogate()
}

public fun CharSequence.commonPrefixWith(other: CharSequence, ignoreCase: Boolean = false): String {
    val leftLength = length
    val rightLength = other.length
    val limit = if (leftLength < rightLength) leftLength else rightLength
    var matched = 0
    while (matched < limit && this[matched].equals(other[matched], ignoreCase)) matched++
    if (hasSurrogatePairAt(matched - 1) || other.hasSurrogatePairAt(matched - 1)) matched--
    return subSequence(0, matched).toString()
}

public fun CharSequence.commonSuffixWith(other: CharSequence, ignoreCase: Boolean = false): String {
    val leftLength = length
    val rightLength = other.length
    val limit = if (leftLength < rightLength) leftLength else rightLength
    var matched = 0
    while (matched < limit && this[leftLength - matched - 1].equals(other[rightLength - matched - 1], ignoreCase)) matched++
    if (hasSurrogatePairAt(leftLength - matched - 1) || other.hasSurrogatePairAt(rightLength - matched - 1)) matched--
    return subSequence(leftLength - matched, leftLength).toString()
}
