package kotlin.collections

private fun checkUnsignedArrayFillRange(size: Int, fromIndex: Int, toIndex: Int) {
    if (fromIndex > toIndex) throw IllegalArgumentException("fromIndex($fromIndex) > toIndex($toIndex)")
    if (fromIndex < 0) throw ArrayIndexOutOfBoundsException("Array index out of range: $fromIndex")
    if (toIndex > size) throw ArrayIndexOutOfBoundsException("Array index out of range: $toIndex")
}

@ExperimentalUnsignedTypes
public fun UByteArray.fill(element: UByte, fromIndex: Int = 0, toIndex: Int = size) {
    checkUnsignedArrayFillRange(size, fromIndex, toIndex)
    var index = fromIndex
    while (index < toIndex) {
        this[index] = element
        index++
    }
}

@ExperimentalUnsignedTypes
public fun UShortArray.fill(element: UShort, fromIndex: Int = 0, toIndex: Int = size) {
    checkUnsignedArrayFillRange(size, fromIndex, toIndex)
    var index = fromIndex
    while (index < toIndex) {
        this[index] = element
        index++
    }
}

@ExperimentalUnsignedTypes
public fun UIntArray.fill(element: UInt, fromIndex: Int = 0, toIndex: Int = size) {
    checkUnsignedArrayFillRange(size, fromIndex, toIndex)
    var index = fromIndex
    while (index < toIndex) {
        this[index] = element
        index++
    }
}

@ExperimentalUnsignedTypes
public fun ULongArray.fill(element: ULong, fromIndex: Int = 0, toIndex: Int = size) {
    checkUnsignedArrayFillRange(size, fromIndex, toIndex)
    var index = fromIndex
    while (index < toIndex) {
        this[index] = element
        index++
    }
}
