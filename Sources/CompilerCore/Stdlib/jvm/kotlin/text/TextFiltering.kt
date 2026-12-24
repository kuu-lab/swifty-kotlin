@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

inline fun String.filter(predicate: (Char) -> Boolean): String { val result = StringBuilder(); val size = this.length; var i = 0; while (i < size) { val c = this[i]; if (predicate(c)) result.append(c); i++ }; return result.toString() }

inline fun String.filterNot(predicate: (Char) -> Boolean): String { val result = StringBuilder(); var i = 0; for (c in this) { if (!predicate(c)) result.append(c); i++ }; return result.toString() }

inline fun String.filterIndexed(predicate: (Int, Char) -> Boolean): String { val result = StringBuilder(); var i = 0; for (c in this) { if (predicate(i, c)) result.append(c); i++ }; return result.toString() }

inline fun CharSequence.filter(predicate: (Char) -> Boolean): CharSequence { val result = StringBuilder(); val size = this.length; var i = 0; while (i < size) { val c = this[i]; if (predicate(c)) result.append(c); i++ }; return result }

inline fun CharSequence.filterNot(predicate: (Char) -> Boolean): CharSequence { val result = StringBuilder(); var i = 0; for (c in this) { if (!predicate(c)) result.append(c); i++ }; return result }

inline fun CharSequence.filterIndexed(predicate: (Int, Char) -> Boolean): CharSequence { val result = StringBuilder(); var i = 0; for (c in this) { if (predicate(i, c)) result.append(c); i++ }; return result }
