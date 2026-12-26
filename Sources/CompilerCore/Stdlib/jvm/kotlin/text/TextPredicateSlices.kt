@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

inline fun String.takeWhile(predicate: (Char) -> Boolean): String { val size = this.length; var i = 0; while (i < size) { if (!predicate(this[i])) return this.substring(0, i); i++ }; return this }

inline fun String.dropWhile(predicate: (Char) -> Boolean): String { val size = this.length; var i = 0; while (i < size) { if (!predicate(this[i])) return this.substring(i, this.length); i++ }; return "" }

inline fun String.takeLastWhile(predicate: (Char) -> Boolean): String { var i = this.length - 1; while (i >= 0) { if (!predicate(this[i])) return this.substring(i + 1, this.length); i-- }; return this }

inline fun String.dropLastWhile(predicate: (Char) -> Boolean): String { var i = this.length - 1; while (i >= 0) { if (!predicate(this[i])) return this.substring(0, i + 1); i-- }; return "" }

inline fun CharSequence.takeWhile(predicate: (Char) -> Boolean): CharSequence { val size = this.length; var i = 0; while (i < size) { if (!predicate(this[i])) return this.subSequence(0, i); i++ }; return this.subSequence(0, this.length) }

inline fun CharSequence.dropWhile(predicate: (Char) -> Boolean): CharSequence { val size = this.length; var i = 0; while (i < size) { if (!predicate(this[i])) return this.subSequence(i, this.length); i++ }; return "" }

inline fun CharSequence.takeLastWhile(predicate: (Char) -> Boolean): CharSequence { var i = this.length - 1; while (i >= 0) { if (!predicate(this[i])) return this.subSequence(i + 1, this.length); i-- }; return this.subSequence(0, this.length) }

inline fun CharSequence.dropLastWhile(predicate: (Char) -> Boolean): CharSequence { var i = this.length - 1; while (i >= 0) { if (!predicate(this[i])) return this.subSequence(0, i + 1); i-- }; return "" }
