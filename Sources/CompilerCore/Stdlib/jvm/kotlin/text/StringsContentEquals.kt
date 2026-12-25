@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

@kotlin.internal.InlineOnly
public inline fun String.contentEquals(charSequence: CharSequence): Boolean =
    (this as java.lang.String).contentEquals(charSequence)
