@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text
inline fun <R> CharSequence.map(transform: (Char) -> R): List<R> { val result = mutableListOf<R>(); for (c in this) result.add(transform(c)); return result }
inline fun <R> CharSequence.mapIndexed(transform: (Int, Char) -> R): List<R> { val result = mutableListOf<R>(); var i = 0; for (c in this) { result.add(transform(i, c)); i++ }; return result }
inline fun <R: Any> CharSequence.mapNotNull(transform: (Char) -> R?): List<R> { val result = mutableListOf<R>(); for (c in this) { val item = transform(c); if (item != null) result.add(item) }; return result }
inline fun <R: Any> CharSequence.mapIndexedNotNull(transform: (Int, Char) -> R?): List<R> { val result = mutableListOf<R>(); var i = 0; for (c in this) { val item = transform(i, c); if (item != null) result.add(item); i++ }; return result }
inline fun <R> CharSequence.flatMap(transform: (Char) -> Iterable<R>): List<R> { val result = mutableListOf<R>(); var i = 0; for (c in this) { for (item in transform(c)) result.add(item); i++ }; return result }
inline fun <R> CharSequence.flatMapIndexed(transform: (Int, Char) -> Iterable<R>): List<R> { val result = mutableListOf<R>(); var i = 0; for (c in this) { for (item in transform(i, c)) result.add(item); i++ }; return result }
inline fun CharSequence.sumBy(selector: (Char) -> Int): Int { var sum = 0; for (c in this) sum += selector(c); return sum }
inline fun CharSequence.sumByDouble(selector: (Char) -> Double): Double { var sum = 0.0; for (c in this) sum += selector(c); return sum }
inline fun CharSequence.find(predicate: (Char) -> Boolean): Char? { for (c in this) if (predicate(c)) return c; return null }
inline fun CharSequence.findLast(predicate: (Char) -> Boolean): Char? { var i = this.length - 1; while (i >= 0) { val c = this[i]; if (predicate(c)) return c; i-- }; return null }
inline fun CharSequence.count(): Int { return this.length }
inline fun CharSequence.toList(): List<Char> { val result = mutableListOf<Char>(); for (c in this) result.add(c); return result }
inline fun CharSequence.toSet(): Set<Char> { val result = mutableSetOf<Char>(); for (c in this) result.add(c); return result }
inline fun <R> CharSequence.zipWithNext(transform: (Char, Char) -> R): List<R> { val result = mutableListOf<R>(); val size = this.length; var i = 1; while (i < size) { result.add(transform(this[i - 1], this[i])); i++ }; return result }
inline fun buildString(builderAction: StringBuilder.() -> Unit): String { val builder = StringBuilder(); builder.builderAction(); return builder.toString() }
inline fun buildString(capacity: Int, builderAction: StringBuilder.() -> Unit): String { val builder = StringBuilder(capacity); builder.builderAction(); return builder.toString() }
