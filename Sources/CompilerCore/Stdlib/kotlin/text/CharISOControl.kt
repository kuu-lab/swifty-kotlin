@file:kotlin.jvm.JvmName("CharsKt")

package kotlin.text

@kotlin.internal.InlineOnly
public inline fun Char.isISOControl(): Boolean =
    (this >= '\u0000' && this <= '\u001F') || (this >= '\u007F' && this <= '\u009F')
