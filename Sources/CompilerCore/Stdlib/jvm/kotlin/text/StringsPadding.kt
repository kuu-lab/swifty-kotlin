@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

public fun String.padStart(length: Int, padChar: Char = ' '): String {
    if (length < 0) throw IllegalArgumentException("Desired length $length is less than zero.")
    if (length <= this.length) return this
    val result = StringBuilder()
    var n = this.length
    while (n < length) { result.append(padChar); n++ }
    result.append(this)
    return result.toString()
}
public fun String.padEnd(length: Int, padChar: Char = ' '): String {
    if (length < 0) throw IllegalArgumentException("Desired length $length is less than zero.")
    if (length <= this.length) return this
    val result = StringBuilder(this)
    var n = this.length
    while (n < length) { result.append(padChar); n++ }
    return result.toString()
}

public fun CharSequence.padStart(length: Int, padChar: Char = ' '): CharSequence {
    if (length < 0) throw IllegalArgumentException("Desired length $length is less than zero.")
    if (length <= this.length) return subSequence(0, this.length)
    val result = StringBuilder(length)
    var remaining = length - this.length
    while (remaining > 0) { result.append(padChar); remaining-- }
    result.append(this)
    return result
}

public fun CharSequence.padEnd(length: Int, padChar: Char = ' '): CharSequence {
    if (length < 0) throw IllegalArgumentException("Desired length $length is less than zero.")
    if (length <= this.length) return subSequence(0, this.length)
    val result = StringBuilder(length)
    result.append(this)
    var remaining = length - this.length
    while (remaining > 0) { result.append(padChar); remaining-- }
    return result
}
