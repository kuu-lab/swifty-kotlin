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
