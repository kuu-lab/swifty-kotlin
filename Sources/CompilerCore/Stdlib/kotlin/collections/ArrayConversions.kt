package kotlin.collections

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_intArray_toList")
private external fun __kkIntArrayToList(array: IntArray): List<Int>

@KsSymbolName("__kk_shortArray_toList")
private external fun __kkShortArrayToList(array: ShortArray): List<Short>

@KsSymbolName("__kk_byteArray_toList")
private external fun __kkByteArrayToList(array: ByteArray): List<Byte>

@KsSymbolName("__kk_charArray_toList")
private external fun __kkCharArrayToList(array: CharArray): List<Char>

@KsSymbolName("__kk_booleanArray_toList")
private external fun __kkBooleanArrayToList(array: BooleanArray): List<Boolean>

@KsSymbolName("__kk_doubleArray_toList")
private external fun __kkDoubleArrayToList(array: DoubleArray): List<Double>

@KsSymbolName("__kk_floatArray_toList")
private external fun __kkFloatArrayToList(array: FloatArray): List<Float>

@KsSymbolName("__kk_array_asList")
private external fun <T> __kkArrayAsList(array: Array<out T>): List<T>

@KsSymbolName("__kk_intArray_asList")
private external fun __kkIntArrayAsList(array: IntArray): List<Int>

@KsSymbolName("__kk_longArray_asList")
private external fun __kkLongArrayAsList(array: LongArray): List<Long>

@KsSymbolName("__kk_shortArray_asList")
private external fun __kkShortArrayAsList(array: ShortArray): List<Short>

@KsSymbolName("__kk_byteArray_asList")
private external fun __kkByteArrayAsList(array: ByteArray): List<Byte>

@KsSymbolName("__kk_charArray_asList")
private external fun __kkCharArrayAsList(array: CharArray): List<Char>

@KsSymbolName("__kk_booleanArray_asList")
private external fun __kkBooleanArrayAsList(array: BooleanArray): List<Boolean>

@KsSymbolName("__kk_doubleArray_asList")
private external fun __kkDoubleArrayAsList(array: DoubleArray): List<Double>

@KsSymbolName("__kk_floatArray_asList")
private external fun __kkFloatArrayAsList(array: FloatArray): List<Float>

public val IntArray.size: Int get() = __kkIntArraySize(this)
public val LongArray.size: Int get() = __kkLongArraySize(this)
public val ShortArray.size: Int get() = __kkShortArraySize(this)
public val ByteArray.size: Int get() = __kkByteArraySize(this)
public val CharArray.size: Int get() = __kkCharArraySize(this)
public val BooleanArray.size: Int get() = __kkBooleanArraySize(this)
public val DoubleArray.size: Int get() = __kkDoubleArraySize(this)
public val FloatArray.size: Int get() = __kkFloatArraySize(this)

// The parser does not accept a type-parameter list on an extension property;
// a star-projected receiver preserves the generic Array<T> surface.
public val Array<*>.size: Int get() = __kkArraySize(this)
public fun <T> Array<out T>.toList(): List<T> {
    val length = size
    if (length == 0) return emptyList<T>()
    if (length == 1) return listOf(this[0])
    val snapshot = ArrayList<T>(length)
    var index = 0
    while (index < length) {
        snapshot.add(this[index])
        index++
    }
    return snapshot
}

public fun <T> Array<out T>.asIterable(): Iterable<T> = this.asList()

public fun IntArray.toList(): List<Int> = __kkIntArrayToList(this)
public fun LongArray.toList(): List<Long> {
    val length = size
    if (length == 0) return emptyList<Long>()
    if (length == 1) return listOf(this[0])
    val snapshot = ArrayList<Long>(length)
    var index = 0
    while (index < length) {
        snapshot.add(this[index])
        index++
    }
    return snapshot
}
public fun ShortArray.toList(): List<Short> = __kkShortArrayToList(this)
public fun ByteArray.toList(): List<Byte> = __kkByteArrayToList(this)
public fun CharArray.toList(): List<Char> = __kkCharArrayToList(this)
public fun BooleanArray.toList(): List<Boolean> = __kkBooleanArrayToList(this)
public fun DoubleArray.toList(): List<Double> = __kkDoubleArrayToList(this)
public fun FloatArray.toList(): List<Float> = __kkFloatArrayToList(this)

// RF-LOWER-CALL-013: `toMutableList` reuses the type-correct `toList` above
// instead of a separate generic runtime bridge, so Long/ULong elements keep
// the boxing `toList` already applies (a shared `kk_array_toMutableList`
// bridge misread `Long.MIN_VALUE` as the null sentinel).
public fun <T> Array<out T>.toMutableList(): MutableList<T> = this.toList().toMutableList()
public fun IntArray.toMutableList(): MutableList<Int> = this.toList().toMutableList()
public fun LongArray.toMutableList(): MutableList<Long> = this.toList().toMutableList()
public fun ShortArray.toMutableList(): MutableList<Short> = this.toList().toMutableList()
public fun ByteArray.toMutableList(): MutableList<Byte> = this.toList().toMutableList()
public fun CharArray.toMutableList(): MutableList<Char> = this.toList().toMutableList()
public fun BooleanArray.toMutableList(): MutableList<Boolean> = this.toList().toMutableList()
public fun DoubleArray.toMutableList(): MutableList<Double> = this.toList().toMutableList()
public fun FloatArray.toMutableList(): MutableList<Float> = this.toList().toMutableList()

@Suppress("UNCHECKED_CAST")
public fun <T> Array<T>.reversedArray(): Array<T> {
    val length = __kkArraySize(this)
    if (length == 0) return this
    val result = this.copyOf()
    var index = 0
    while (index < length) {
        result[length - index - 1] = this[index]
        index++
    }
    return result
}

public fun <T> Array<out T>.asList(): List<T> = __kkArrayAsList(this)
public fun IntArray.asList(): List<Int> = __kkIntArrayAsList(this)
public fun LongArray.asList(): List<Long> = __kkLongArrayAsList(this)
public fun ShortArray.asList(): List<Short> = __kkShortArrayAsList(this)
public fun ByteArray.asList(): List<Byte> = __kkByteArrayAsList(this)
public fun CharArray.asList(): List<Char> = __kkCharArrayAsList(this)
public fun BooleanArray.asList(): List<Boolean> = __kkBooleanArrayAsList(this)
public fun DoubleArray.asList(): List<Double> = __kkDoubleArrayAsList(this)
public fun FloatArray.asList(): List<Float> = __kkFloatArrayAsList(this)

public fun IntArray.asIterable(): Iterable<Int> = this.asList()
public fun LongArray.asIterable(): Iterable<Long> = this.asList()
public fun ShortArray.asIterable(): Iterable<Short> = this.asList()
public fun ByteArray.asIterable(): Iterable<Byte> = this.asList()
public fun CharArray.asIterable(): Iterable<Char> = this.asList()
public fun BooleanArray.asIterable(): Iterable<Boolean> = this.asList()
public fun DoubleArray.asIterable(): Iterable<Double> = this.asList()
public fun FloatArray.asIterable(): Iterable<Float> = this.asList()

@Suppress("UNCHECKED_CAST")
public inline fun <reified T> List<T>.toTypedArray(): Array<T> {
    val size = this.size
    val result = arrayOfNulls<T>(size)
    var i = 0
    while (i < size) {
        result[i] = this[i]
        i++
    }
    return result as Array<T>
}

@ExperimentalUnsignedTypes
public fun UIntArray.toUIntArray(): UIntArray = copyOf()

@ExperimentalUnsignedTypes
public fun IntArray.toUIntArray(): UIntArray {
    val result = UIntArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toUInt()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun Array<out UInt>.toUIntArray(): UIntArray {
    val size = this.size
    val result = UIntArray(size)
    var i = 0
    while (i < size) {
        result[i] = this[i]
        i++
    }
    return result
}

@Suppress("UNCHECKED_CAST")
public fun <K, V> Array<out Pair<K, V>>.toMap(): Map<K, V> {
    if (size == 0) return emptyMap<K, V>()
    if (size == 1) return mapOf(this[0])
    val result = mutableMapOf<K, V>()
    for (pair in this) result[pair.first] = pair.second
    return result as Map<K, V>
}

@IgnorableReturnValue
@Suppress("UNCHECKED_CAST")
public fun <K, V, M : MutableMap<in K, in V>> Array<out Pair<K, V>>.toMap(destination: M): M {
    // The bundled MutableMap stub exposes invariant operator parameters; the
    // official contravariant API permits every K/V write to this destination.
    val typedDestination = destination as MutableMap<K, V>
    for (pair in this) typedDestination[pair.first] = pair.second
    return destination
}
