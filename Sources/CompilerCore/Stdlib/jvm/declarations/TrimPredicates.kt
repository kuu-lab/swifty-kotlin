package kotlin.text

// Inline consumer bodies mirror the public runtime implementations in kotlin/text/Strings.kt.

public inline fun CharSequence.trim(predicate: (Char) -> Boolean): CharSequence {
    var startIndex = 0
    var endIndex = length - 1
    var startFound = false
    while (startIndex <= endIndex) {
        val index = if (!startFound) startIndex else endIndex
        val match = predicate(this[index])
        if (!startFound) {
            if (!match) startFound = true else startIndex += 1
        } else {
            if (!match) break else endIndex -= 1
        }
    }
    return this.subSequence(startIndex, endIndex + 1)
}

public inline fun CharSequence.trimStart(predicate: (Char) -> Boolean): CharSequence {
    val endIndex = length
    var index = 0
    while (index < endIndex) {
        if (!predicate(this[index])) return this.subSequence(index, length)
        index += 1
    }
    return ""
}

public inline fun CharSequence.trimEnd(predicate: (Char) -> Boolean): CharSequence {
    var index = length - 1
    while (index >= 0) {
        if (!predicate(this[index])) return this.subSequence(0, index + 1)
        index -= 1
    }
    return ""
}

public inline fun String.trim(predicate: (Char) -> Boolean): String =
    (this as CharSequence).trim(predicate).toString()

public inline fun String.trimStart(predicate: (Char) -> Boolean): String =
    (this as CharSequence).trimStart(predicate).toString()

public inline fun String.trimEnd(predicate: (Char) -> Boolean): String =
    (this as CharSequence).trimEnd(predicate).toString()
