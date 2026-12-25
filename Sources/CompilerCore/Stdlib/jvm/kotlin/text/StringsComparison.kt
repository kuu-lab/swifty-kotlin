@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

import kotlin.jvm.internal.__jvmCompareToIgnoreCase

public fun String.compareTo(other: String, ignoreCase: Boolean = false): Int {
    if (ignoreCase) return __jvmCompareToIgnoreCase(this, other)
    val limit = if (this.length < other.length) this.length else other.length
    var index = 0
    while (index < limit) {
        val a = this[index]
        val b = other[index]
        if (a != b) return a.code - b.code
        index++
    }
    return this.length - other.length
}
