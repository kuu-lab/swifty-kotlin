@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

import kotlin.jvm.internal.__jvmParseDouble
import kotlin.jvm.internal.__jvmParseFloat

@kotlin.internal.InlineOnly
internal inline fun parseFloatOrNull(value: String): Float? {
    try { return __jvmParseFloat(value) } catch (error: NumberFormatException) { return null }
}

@kotlin.internal.InlineOnly
internal inline fun parseDoubleOrNull(value: String): Double? {
    try { return __jvmParseDouble(value) } catch (error: NumberFormatException) { return null }
}
