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
