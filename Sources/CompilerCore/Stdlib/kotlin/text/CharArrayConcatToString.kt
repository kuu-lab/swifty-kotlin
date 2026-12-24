package kotlin.text

@KsSymbolName("__kk_chararray_concatToString")
private external fun concatCharArray(array: CharArray): String

@SinceKotlin("1.4")
public fun CharArray.concatToString(): String = concatCharArray(this)

@SinceKotlin("1.4")
public fun CharArray.concatToString(startIndex: Int = 0, endIndex: Int = this.size): String {
    if (startIndex < 0 || endIndex > this.size) throw IndexOutOfBoundsException()
    if (startIndex > endIndex) throw IllegalArgumentException()

    val result = CharArray(endIndex - startIndex)
    var index = startIndex
    while (index < endIndex) {
        result[index - startIndex] = this[index]
        index++
    }
    return result.concatToString()
}
