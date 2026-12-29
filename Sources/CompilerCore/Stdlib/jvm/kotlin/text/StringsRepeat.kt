@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun CharSequence.repeat(n: Int): String {
    if (n < 0) throw IllegalArgumentException("Count 'n' must be non-negative, but was $n.")
    return when (n) {
        0 -> ""
        1 -> this.toString()
        else -> when (length) {
            0 -> ""
            1 -> {
                val char = this[0]
                CharArray(n) { char }.concatToString()
            }
            else -> {
                val result = StringBuilder(n * length)
                for (index in 0 until n) result.append(this)
                result.toString()
            }
        }
    }
}
