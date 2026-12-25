@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

import kotlin.jvm.internal.__jvmLowerChar
import kotlin.jvm.internal.__jvmUpperChar

public fun String.compareTo(other: String, ignoreCase: Boolean = false): Int {
    val limit = if (this.length < other.length) this.length else other.length
    var index = 0
    while (index < limit) {
        var a = this[index]
        var b = other[index]
        if (a != b) {
            if (ignoreCase) {
                a = __jvmLowerChar(__jvmUpperChar(a))
                b = __jvmLowerChar(__jvmUpperChar(b))
            }
            if (a != b) return a.code - b.code
        }
        index++
    }
    return this.length - other.length
}

public fun String.regionMatches(thisOffset: Int, other: String, otherOffset: Int, length: Int, ignoreCase: Boolean = false): Boolean =
    if (ignoreCase) (this as java.lang.String).regionMatches(true, thisOffset, other, otherOffset, length)
    else (this as java.lang.String).regionMatches(thisOffset, other, otherOffset, length)

public fun CharSequence.regionMatches(thisOffset: Int, other: CharSequence, otherOffset: Int, length: Int, ignoreCase: Boolean = false): Boolean {
    if (this is String && other is String) return this.regionMatches(thisOffset, other, otherOffset, length, ignoreCase)
    if (otherOffset < 0 || thisOffset < 0 || thisOffset > this.length - length || otherOffset > other.length - length) return false
    var index = 0
    while (index < length) {
        if (!this[thisOffset + index].equals(other[otherOffset + index], ignoreCase)) return false
        index++
    }
    return true
}
