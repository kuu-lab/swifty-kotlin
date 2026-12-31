@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxWithOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
public fun CharSequence.maxWith(comparator: Comparator<in Char>): Char {
    if (length == 0) throw NoSuchElementException()
    var result = this[0]
    val end = length
    for (i in 1 until end) {
        val element = this[i]
        if (comparator.compare(result, element) < 0) result = element
    }
    return result
}

@SinceKotlin("1.4")
public fun CharSequence.maxWithOrNull(comparator: Comparator<in Char>): Char? {
    if (length == 0) return null
    var result = this[0]
    val end = length
    for (i in 1 until end) {
        val element = this[i]
        if (comparator.compare(result, element) < 0) result = element
    }
    return result
}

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
public fun CharSequence.single(): Char {
    return when (length) {
        0 -> throw NoSuchElementException("Char sequence is empty.")
        1 -> this[0]
        else -> throw IllegalArgumentException("Char sequence has more than one element.")
    }
}

public fun CharSequence.singleOrNull(): Char? = if (length == 1) this[0] else null

public fun CharSequence.firstOrNull(): Char? = if (this.length == 0) null else this[0]
public fun CharSequence.lastOrNull(): Char? = if (this.length == 0) null else this[this.length - 1]

public fun CharSequence.getOrNull(index: Int): Char? =
    if (index >= 0 && index < length) get(index) else null

@kotlin.internal.InlineOnly
public inline fun CharSequence.elementAt(index: Int): Char = get(index)

@kotlin.internal.InlineOnly
public inline fun CharSequence.elementAtOrNull(index: Int): Char? = getOrNull(index)

@SinceKotlin("1.3")
public fun CharSequence.random(random: kotlin.random.Random): Char {
    if (length == 0) throw NoSuchElementException("Char sequence is empty.")
    return get(random.nextInt(length))
}

@SinceKotlin("1.4")
public fun CharSequence.randomOrNull(random: kotlin.random.Random): Char? {
    if (length == 0) return null
    return get(random.nextInt(length))
}
