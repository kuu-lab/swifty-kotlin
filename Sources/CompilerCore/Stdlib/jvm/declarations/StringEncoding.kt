package kotlin.text

@kotlin.internal.InlineOnly
inline fun String.toByteArray(charset: Charset): ByteArray = (this as java.lang.String).getBytes(charset)
