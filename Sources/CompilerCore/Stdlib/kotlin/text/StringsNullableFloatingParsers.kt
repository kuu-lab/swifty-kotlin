@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

public fun String.toFloatOrNull(): Float? = parseFloatOrNull(this)

public fun String.toDoubleOrNull(): Double? = parseDoubleOrNull(this)
