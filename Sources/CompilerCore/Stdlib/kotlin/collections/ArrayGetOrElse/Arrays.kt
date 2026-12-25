package kotlin.collections

public inline fun <T> Array<out T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T =
    getOrElse(index, defaultValue)

public inline fun <T> Array<out T>.getOrElse(index: Int, defaultValue: (Int) -> T): T =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun IntArray.getOrElse(index: Int, defaultValue: (Int) -> Int): Int =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun IntArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Int): Int =
    getOrElse(index, defaultValue)

public inline fun LongArray.getOrElse(index: Int, defaultValue: (Int) -> Long): Long =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun LongArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Long): Long =
    getOrElse(index, defaultValue)

public inline fun ByteArray.getOrElse(index: Int, defaultValue: (Int) -> Byte): Byte =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun ByteArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Byte): Byte =
    getOrElse(index, defaultValue)

public inline fun ShortArray.getOrElse(index: Int, defaultValue: (Int) -> Short): Short =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun ShortArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Short): Short =
    getOrElse(index, defaultValue)

public inline fun CharArray.getOrElse(index: Int, defaultValue: (Int) -> Char): Char =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun CharArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Char): Char =
    getOrElse(index, defaultValue)

public inline fun BooleanArray.getOrElse(index: Int, defaultValue: (Int) -> Boolean): Boolean =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun BooleanArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Boolean): Boolean =
    getOrElse(index, defaultValue)

public inline fun FloatArray.getOrElse(index: Int, defaultValue: (Int) -> Float): Float =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun FloatArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Float): Float =
    getOrElse(index, defaultValue)

public inline fun DoubleArray.getOrElse(index: Int, defaultValue: (Int) -> Double): Double =
    if (index >= 0 && index < size) this[index] else defaultValue(index)

public inline fun DoubleArray.elementAtOrElse(index: Int, defaultValue: (Int) -> Double): Double =
    getOrElse(index, defaultValue)
