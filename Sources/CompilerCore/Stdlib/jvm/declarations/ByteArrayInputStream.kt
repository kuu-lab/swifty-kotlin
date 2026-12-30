package kotlin.io

@kotlin.internal.InlineOnly
public inline fun ByteArray.inputStream(): java.io.ByteArrayInputStream =
    java.io.ByteArrayInputStream(this)

@kotlin.internal.InlineOnly
public inline fun ByteArray.inputStream(offset: Int, length: Int): java.io.ByteArrayInputStream =
    java.io.ByteArrayInputStream(this, offset, length)
