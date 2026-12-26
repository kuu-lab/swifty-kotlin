@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

import kotlin.jvm.internal.__jvmSubstring

public fun String.substringBefore(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringBefore(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringAfter(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + delimiter.length, this.length)
}

public fun String.substringAfter(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + 1, this.length)
}

public fun String.substringBeforeLast(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringBeforeLast(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index)
}

public fun String.substringAfterLast(delimiter: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + delimiter.length, this.length)
}

public fun String.substringAfterLast(delimiter: Char, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, index + 1, this.length)
}

public fun String.replaceBefore(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceBefore(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceAfter(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + delimiter.length) + replacement
}

public fun String.replaceAfter(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.indexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + 1) + replacement
}

public fun String.replaceBeforeLast(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceBeforeLast(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else replacement + __jvmSubstring(this, index, this.length)
}

public fun String.replaceAfterLast(delimiter: String, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + delimiter.length) + replacement
}

public fun String.replaceAfterLast(delimiter: Char, replacement: String, missingDelimiterValue: String = this): String {
    val index = this.lastIndexOf(delimiter)
    return if (index < 0) missingDelimiterValue else __jvmSubstring(this, 0, index + 1) + replacement
}
