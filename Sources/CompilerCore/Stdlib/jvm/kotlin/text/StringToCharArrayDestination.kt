@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

@kotlin.internal.InlineOnly
@IgnorableReturnValue
public inline fun String.toCharArray(
    destination: CharArray,
    destinationOffset: Int = 0,
    startIndex: Int = 0,
    endIndex: Int = length
): CharArray {
    (this as java.lang.String).getChars(startIndex, endIndex, destination, destinationOffset)
    return destination
}
