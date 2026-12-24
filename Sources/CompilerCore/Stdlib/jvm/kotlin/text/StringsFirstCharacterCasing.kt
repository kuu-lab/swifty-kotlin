@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

import kotlin.OverloadResolutionByLambdaReturnType
import kotlin.experimental.ExperimentalTypeInference
import kotlin.jvm.JvmName
import kotlin.jvm.internal.__jvmIsLowerChar
import kotlin.jvm.internal.__jvmTitleChar
import kotlin.jvm.internal.__jvmUpperChar
import kotlin.jvm.internal.__jvmLowercase
import kotlin.jvm.internal.__jvmUppercase
import kotlin.jvm.internal.__jvmSubstring

@Deprecated("Use replaceFirstChar instead.")
public fun String.capitalize(): String {
    val locale = java.util.Locale.getDefault()
    if (this.length == 0) return this
    val first = this[0]
    if (!__jvmIsLowerChar(first)) return this
    val title = __jvmTitleChar(first)
    val upper = __jvmUpperChar(first)
    val capitalizedFirst = if (title != upper) title.toString() else __jvmUppercase(__jvmSubstring(this, 0, 1), locale)
    return capitalizedFirst + __jvmSubstring(this, 1, this.length)
}

@Deprecated("Use replaceFirstChar instead.")
public fun String.decapitalize(): String {
    if (this.length == 0 || __jvmIsLowerChar(this[0])) return this
    val first = __jvmLowercase(__jvmSubstring(this, 0, 1), java.util.Locale.getDefault())
    return first + __jvmSubstring(this, 1, this.length)
}

@SinceKotlin("1.5")
@OptIn(ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@JvmName("replaceFirstCharWithChar")
@kotlin.internal.InlineOnly
public inline fun String.replaceFirstChar(transform: (Char) -> Char): String =
    if (length != 0) transform(this[0]) + substring(1) else this

@SinceKotlin("1.5")
@OptIn(ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@JvmName("replaceFirstCharWithCharSequence")
@kotlin.internal.InlineOnly
public inline fun String.replaceFirstChar(transform: (Char) -> CharSequence): String =
    if (length != 0) transform(this[0]).toString() + substring(1) else this
