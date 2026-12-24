@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

inline fun CharSequence.any(predicate: (Char) -> Boolean): Boolean { for (c in this) if (predicate(c)) return true; return false }

inline fun CharSequence.all(predicate: (Char) -> Boolean): Boolean { for (c in this) if (!predicate(c)) return false; return true }

inline fun CharSequence.none(predicate: (Char) -> Boolean): Boolean { for (c in this) if (predicate(c)) return false; return true }

inline fun CharSequence.count(predicate: (Char) -> Boolean): Int { var count = 0; for (c in this) if (predicate(c)) count++; return count }

inline fun CharSequence.any(): Boolean { return this.length != 0 }

inline fun CharSequence.none(): Boolean { return this.length == 0 }
