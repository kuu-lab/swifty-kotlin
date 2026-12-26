package kotlin

@kotlin.internal.InlineOnly
public inline fun String(bytes: ByteArray): String =
    String(bytes, kotlin.text.Charsets.UTF_8)

@kotlin.internal.InlineOnly
public inline fun String(bytes: ByteArray, offset: Int, length: Int): String =
    String(bytes, offset, length, kotlin.text.Charsets.UTF_8)
