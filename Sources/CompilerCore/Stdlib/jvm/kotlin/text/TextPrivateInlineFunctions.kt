@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text
inline fun <R> CharSequence.flatMapIndexed(transform: (Int, Char) -> Iterable<R>): List<R> { val result = mutableListOf<R>(); var i = 0; for (c in this) { for (item in transform(i, c)) result.add(item); i++ }; return result }
inline fun CharSequence.find(predicate: (Char) -> Boolean): Char? { for (c in this) if (predicate(c)) return c; return null }
inline fun CharSequence.findLast(predicate: (Char) -> Boolean): Char? { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; return null }
inline fun CharSequence.count(): Int { return this.length }
inline fun buildString(builderAction: StringBuilder.() -> Unit): String { val builder = StringBuilder(); builder.builderAction(); return builder.toString() }
inline fun buildString(capacity: Int, builderAction: StringBuilder.() -> Unit): String { val builder = StringBuilder(capacity); builder.builderAction(); return builder.toString() }
