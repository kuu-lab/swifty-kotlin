@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun Collection<Boolean>.toBooleanArray(): BooleanArray {
    val result = BooleanArray(size)
    var index = 0
    for (value in this) {
        result[index] = value
        index += 1
    }
    return result
}

public fun Collection<Int>.toIntArray(): IntArray {
    val result = IntArray(size)
    var index = 0
    for (value in this) {
        result[index] = value
        index += 1
    }
    return result
}

public fun Collection<Byte>.toByteArray(): ByteArray {
    val array = ByteArray(size)
    var index = 0
    for (element in this) array[index++] = element
    return array
}

public fun Collection<Float>.toFloatArray(): FloatArray {
    val array = FloatArray(size)
    var index = 0
    for (element in this) array[index++] = element
    return array
}

public fun Collection<Long>.toLongArray(): LongArray {
    val array = LongArray(size)
    var index = 0
    for (element in this) array[index++] = element
    return array
}

public fun Collection<Char>.toCharArray(): CharArray {
    val array = CharArray(size)
    var index = 0
    for (element in this) array[index++] = element
    return array
}

public fun Collection<Short>.toShortArray(): ShortArray {
    val array = ShortArray(size)
    var index = 0
    for (element in this) array[index++] = element
    return array
}

public fun Collection<Double>.toDoubleArray(): DoubleArray {
    val array = DoubleArray(size)
    var index = 0
    for (element in this) array[index++] = element
    return array
}
