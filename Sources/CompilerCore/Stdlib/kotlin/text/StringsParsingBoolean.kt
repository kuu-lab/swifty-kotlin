@file:kotlin.jvm.JvmName("StringsKt")
package kotlin.text

public fun String.toBooleanStrict(): Boolean {
    if (this == "true") return true
    if (this == "false") return false
    throw IllegalArgumentException("The string doesn't represent a boolean value: $this")
}
public fun String.toBooleanStrictOrNull(): Boolean? = if (this == "true") true else if (this == "false") false else null
