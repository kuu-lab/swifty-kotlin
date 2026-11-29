package kotlin.text

@kotlin.internal.InlineOnly
inline fun String.toByteArray(charset: Charset): ByteArray = (this as java.lang.String).getBytes(charset)

// Kotlin/JVM publishes these extension functions through the public StringsKt facade.
fun String.encodeToByteArray(): ByteArray = null!!

fun String.encodeToByteArray(
    startIndex: Int = null!!,
    endIndex: Int = null!!,
    throwOnInvalidSequence: Boolean = null!!
): ByteArray = null!!
