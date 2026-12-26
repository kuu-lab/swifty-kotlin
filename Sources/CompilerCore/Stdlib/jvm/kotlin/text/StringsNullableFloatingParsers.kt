@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

import kotlin.jvm.internal.__jvmParseDouble
import kotlin.jvm.internal.__jvmParseFloat

public fun String.toFloatOrNull(): Float? {
    try { return __jvmParseFloat(this) } catch (error: NumberFormatException) { return null }
}

public fun String.toDoubleOrNull(): Double? {
    try { return __jvmParseDouble(this) } catch (error: NumberFormatException) { return null }
}
