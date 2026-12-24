package kotlin.collections

public fun <T> Array<out T>.getOrNull(index: Int): T? =
    if (index >= 0 && index < size) this[index] else null

public fun IntArray.getOrNull(index: Int): Int? =
    if (index >= 0 && index < size) this[index] else null

public fun LongArray.getOrNull(index: Int): Long? =
    if (index >= 0 && index < size) this[index] else null

public fun ByteArray.getOrNull(index: Int): Byte? =
    if (index >= 0 && index < size) this[index] else null

public fun ShortArray.getOrNull(index: Int): Short? =
    if (index >= 0 && index < size) this[index] else null

public fun CharArray.getOrNull(index: Int): Char? =
    if (index >= 0 && index < size) this[index] else null

public fun BooleanArray.getOrNull(index: Int): Boolean? =
    if (index >= 0 && index < size) this[index] else null

public fun FloatArray.getOrNull(index: Int): Float? =
    if (index >= 0 && index < size) this[index] else null

public fun DoubleArray.getOrNull(index: Int): Double? =
    if (index >= 0 && index < size) this[index] else null
