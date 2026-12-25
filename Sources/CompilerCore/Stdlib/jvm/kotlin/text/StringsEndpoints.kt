@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

public fun CharSequence.first(): Char {
    if (this.length == 0) throw NoSuchElementException("Char sequence is empty.")
    return this[0]
}
@SinceKotlin("1.7")
@kotlin.jvm.JvmName("minOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public fun CharSequence.min(): Char {
    if (length == 0) throw NoSuchElementException()
    var result = this[0]
    val end = length
    for (i in 1 until end) {
        val element = this[i]
        if (element < result) result = element
    }
    return result
}

@SinceKotlin("1.4")
public fun CharSequence.minOrNull(): Char? {
    if (length == 0) return null
    var result = this[0]
    val end = length
    for (i in 1 until end) {
        val element = this[i]
        if (element < result) result = element
    }
    return result
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public fun CharSequence.max(): Char {
    if (length == 0) throw NoSuchElementException()
    var result = this[0]
    val end = length
    for (i in 1 until end) {
        val element = this[i]
        if (element > result) result = element
    }
    return result
}

@SinceKotlin("1.4")
public fun CharSequence.maxOrNull(): Char? {
    if (length == 0) return null
    var result = this[0]
    val end = length
    for (i in 1 until end) {
        val element = this[i]
        if (element > result) result = element
    }
    return result
}

public fun CharSequence.last(): Char {
    if (this.length == 0) throw NoSuchElementException("Char sequence is empty.")
    return this[this.length - 1]
}
public fun CharSequence.firstOrNull(): Char? = if (this.length == 0) null else this[0]
public fun CharSequence.lastOrNull(): Char? = if (this.length == 0) null else this[this.length - 1]
