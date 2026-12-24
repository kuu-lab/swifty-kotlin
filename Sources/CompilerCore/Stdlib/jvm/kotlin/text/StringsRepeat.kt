@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.repeat(n: Int): String {
    if (n < 0) throw IllegalArgumentException("Count 'n' must be non-negative, but was $n.")
    val result = StringBuilder()
    var index = 0
    while (index < n) { result.append(this); index++ }
    return result.toString()
}
