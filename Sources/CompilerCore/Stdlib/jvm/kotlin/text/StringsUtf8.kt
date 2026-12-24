@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

import kotlin.jvm.internal.__jvmUtf8String
import kotlin.jvm.internal.__jvmUtf8Bytes
import kotlin.jvm.internal.__jvmMalformedInputException

public fun ByteArray.decodeToString(): String = __jvmUtf8String(this, "UTF-8")
public fun String.encodeToByteArray(): ByteArray = __jvmUtf8Bytes(this, "UTF-8")
public fun String.encodeToByteArray(startIndex: Int = 0, endIndex: Int = this.length, throwOnInvalidSequence: Boolean = false): ByteArray {
    if (startIndex < 0 || endIndex > length) throw IndexOutOfBoundsException("startIndex: $startIndex, endIndex: $endIndex, size: $length")
    if (startIndex > endIndex) throw IllegalArgumentException("startIndex: $startIndex > endIndex: $endIndex")
    if (throwOnInvalidSequence) {
        var index = startIndex
        while (index < endIndex) {
            val code = this[index].code
            if (code in 0xD800..0xDBFF && index + 1 < endIndex && this[index + 1].code in 0xDC00..0xDFFF) {
                index += 2
                continue
            }
            if (code in 0xD800..0xDFFF) throw __jvmMalformedInputException(1)
            index++
        }
    }
    return __jvmUtf8Bytes(substring(startIndex, endIndex), "UTF-8")
}
