@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

public fun CharSequence.first(): Char {
    if (this.length == 0) throw NoSuchElementException("Char sequence is empty.")
    return this[0]
}
public fun CharSequence.last(): Char {
    if (this.length == 0) throw NoSuchElementException("Char sequence is empty.")
    return this[this.length - 1]
}
public fun CharSequence.firstOrNull(): Char? = if (this.length == 0) null else this[0]
public fun CharSequence.lastOrNull(): Char? = if (this.length == 0) null else this[this.length - 1]

public fun CharSequence.getOrNull(index: Int): Char? =
    if (index >= 0 && index < length) get(index) else null

@kotlin.internal.InlineOnly
public inline fun CharSequence.elementAt(index: Int): Char = get(index)

@kotlin.internal.InlineOnly
public inline fun CharSequence.elementAtOrNull(index: Int): Char? = getOrNull(index)
