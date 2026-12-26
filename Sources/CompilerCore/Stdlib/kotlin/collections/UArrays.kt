@file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

package kotlin.collections

import kotlin.contracts.ExperimentalContracts
import kotlin.contracts.InvocationKind
import kotlin.contracts.contract
import kotlin.internal.KsSymbolName
import kotlin.random.Random

// A signed primitive array and its unsigned counterpart share the same backing
// storage; the conversion reinterprets the same array handle rather than copying,
// so it is delegated to the __kk_* runtime bridges.

@KsSymbolName("__kk_byteArray_asUByteArray")
private external fun ByteArray.__asUByteArrayView(): UByteArray

@KsSymbolName("__kk_shortArray_asUShortArray")
private external fun ShortArray.__asUShortArrayView(): UShortArray

@KsSymbolName("__kk_intArray_asUIntArray")
private external fun IntArray.__asUIntArrayView(): UIntArray

@KsSymbolName("__kk_longArray_asULongArray")
private external fun LongArray.__asULongArrayView(): ULongArray

@KsSymbolName("__kk_uByteArray_asByteArray")
private external fun UByteArray.__asByteArrayView(): ByteArray

@KsSymbolName("__kk_uShortArray_asShortArray")
private external fun UShortArray.__asShortArrayView(): ShortArray

@KsSymbolName("__kk_uIntArray_asIntArray")
private external fun UIntArray.__asIntArrayView(): IntArray

@KsSymbolName("__kk_uLongArray_asLongArray")
private external fun ULongArray.__asLongArrayView(): LongArray

@KsSymbolName("__kk_uByteArray_toList")
private external fun __kkUByteArrayToList(array: UByteArray): List<UByte>

@KsSymbolName("__kk_uShortArray_toList")
private external fun __kkUShortArrayToList(array: UShortArray): List<UShort>

@KsSymbolName("__kk_uIntArray_toList")
private external fun __kkUIntArrayToList(array: UIntArray): List<UInt>

@KsSymbolName("__kk_uLongArray_toList")
private external fun __kkULongArrayToList(array: ULongArray): List<ULong>

@KsSymbolName("__kk_uByteArray_asList")
private external fun __kkUByteArrayAsList(array: UByteArray): List<UByte>

@KsSymbolName("__kk_uShortArray_asList")
private external fun __kkUShortArrayAsList(array: UShortArray): List<UShort>

@KsSymbolName("__kk_uIntArray_asList")
private external fun __kkUIntArrayAsList(array: UIntArray): List<UInt>

@KsSymbolName("__kk_uLongArray_asList")
private external fun __kkULongArrayAsList(array: ULongArray): List<ULong>

@ExperimentalUnsignedTypes
public fun ByteArray.asUByteArray(): UByteArray = this.__asUByteArrayView()

@ExperimentalUnsignedTypes
public fun ShortArray.asUShortArray(): UShortArray = this.__asUShortArrayView()

@ExperimentalUnsignedTypes
public fun IntArray.asUIntArray(): UIntArray = this.__asUIntArrayView()

@ExperimentalUnsignedTypes
public fun LongArray.asULongArray(): ULongArray = this.__asULongArrayView()

@ExperimentalUnsignedTypes
public fun UByteArray.asByteArray(): ByteArray = this.__asByteArrayView()

@ExperimentalUnsignedTypes
public fun UShortArray.asShortArray(): ShortArray = this.__asShortArrayView()

@ExperimentalUnsignedTypes
public fun UIntArray.asIntArray(): IntArray = this.__asIntArrayView()

@ExperimentalUnsignedTypes
public fun ULongArray.asLongArray(): LongArray = this.__asLongArrayView()

// Unlike the as*Array views above, these return fresh storage. Elements are
// converted one by one (the same-width toU*/to* reinterpretation), matching
// upstream _UArrays.kt semantics: byteArrayOf(1, -1).toUByteArray() -> [1, 255].

@ExperimentalUnsignedTypes
public fun ByteArray.toUByteArray(): UByteArray {
    val result = UByteArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toUByte()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun ShortArray.toUShortArray(): UShortArray {
    val result = UShortArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toUShort()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun LongArray.toULongArray(): ULongArray {
    val result = ULongArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toULong()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun UByteArray.toByteArray(): ByteArray {
    val result = ByteArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toByte()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun UShortArray.toShortArray(): ShortArray {
    val result = ShortArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toShort()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun UIntArray.toIntArray(): IntArray {
    val result = IntArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toInt()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun ULongArray.toLongArray(): LongArray {
    val result = LongArray(this.size)
    var i = 0
    while (i < this.size) {
        result[i] = this[i].toLong()
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun UByteArray.toUByteArray(): UByteArray = copyOf()

@ExperimentalUnsignedTypes
public fun UShortArray.toUShortArray(): UShortArray = copyOf()

@ExperimentalUnsignedTypes
public fun ULongArray.toULongArray(): ULongArray = copyOf()

@ExperimentalUnsignedTypes
public fun Array<out UByte>.toUByteArray(): UByteArray {
    val size = this.size
    val result = UByteArray(size)
    var i = 0
    while (i < size) {
        result[i] = this[i]
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun Array<out UShort>.toUShortArray(): UShortArray {
    val size = this.size
    val result = UShortArray(size)
    var i = 0
    while (i < size) {
        result[i] = this[i]
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public fun Array<out ULong>.toULongArray(): ULongArray {
    val size = this.size
    val result = ULongArray(size)
    var i = 0
    while (i < size) {
        result[i] = this[i]
        i++
    }
    return result
}

@ExperimentalUnsignedTypes
public val UByteArray.size: Int get() = __kkUByteArraySize(this)
@ExperimentalUnsignedTypes
public val UShortArray.size: Int get() = __kkUShortArraySize(this)
@ExperimentalUnsignedTypes
public val UIntArray.size: Int get() = __kkUIntArraySize(this)
@ExperimentalUnsignedTypes
public val ULongArray.size: Int get() = __kkULongArraySize(this)

@ExperimentalUnsignedTypes
public inline fun UByteArray.isNotEmpty(): Boolean = size != 0
@ExperimentalUnsignedTypes
public inline fun UShortArray.isNotEmpty(): Boolean = size != 0
@ExperimentalUnsignedTypes
public inline fun UIntArray.isNotEmpty(): Boolean = size != 0
@ExperimentalUnsignedTypes
public inline fun ULongArray.isNotEmpty(): Boolean = size != 0

@ExperimentalUnsignedTypes
public val UByteArray.lastIndex: Int get() = this.size - 1
@ExperimentalUnsignedTypes
public val UByteArray.indices: IntRange get() = 0..this.lastIndex
@ExperimentalUnsignedTypes
public val UShortArray.lastIndex: Int get() = this.size - 1
@ExperimentalUnsignedTypes
public val UShortArray.indices: IntRange get() = 0..this.lastIndex
@ExperimentalUnsignedTypes
public val UIntArray.lastIndex: Int get() = this.size - 1
@ExperimentalUnsignedTypes
public val UIntArray.indices: IntRange get() = 0..this.lastIndex
@ExperimentalUnsignedTypes
public val ULongArray.lastIndex: Int get() = this.size - 1
@ExperimentalUnsignedTypes
public val ULongArray.indices: IntRange get() = 0..this.lastIndex

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UByteArray.slice(indices: Iterable<Int>): List<UByte> {
    val result = mutableListOf<UByte>()
    for (index in indices) {
        result.add(this[index])
    }
    return result
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UShortArray.slice(indices: Iterable<Int>): List<UShort> {
    val result = mutableListOf<UShort>()
    for (index in indices) {
        result.add(this[index])
    }
    return result
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UIntArray.slice(indices: Iterable<Int>): List<UInt> {
    val result = mutableListOf<UInt>()
    for (index in indices) {
        result.add(this[index])
    }
    return result
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun ULongArray.slice(indices: Iterable<Int>): List<ULong> {
    val result = mutableListOf<ULong>()
    for (index in indices) {
        result.add(this[index])
    }
    return result
}

@ExperimentalUnsignedTypes
public fun UByteArray.toList(): List<UByte> = __kkUByteArrayToList(this)
@ExperimentalUnsignedTypes
public fun UShortArray.toList(): List<UShort> = __kkUShortArrayToList(this)
@ExperimentalUnsignedTypes
public fun UIntArray.toList(): List<UInt> = __kkUIntArrayToList(this)
@ExperimentalUnsignedTypes
public fun ULongArray.toList(): List<ULong> = __kkULongArrayToList(this)

// RF-LOWER-CALL-013: reuse the type-correct `toList` above instead of the
// generic `kk_array_toMutableList` bridge, which boxed unsigned elements as
// signed (ULong.MAX_VALUE printed as -1).
@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UByteArray.dropLast(n: Int): List<UByte> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().take(size - n)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UShortArray.dropLast(n: Int): List<UShort> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().take(size - n)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UIntArray.dropLast(n: Int): List<UInt> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().take(size - n)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun ULongArray.dropLast(n: Int): List<ULong> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().take(size - n)
}

@ExperimentalUnsignedTypes
public fun UByteArray.toMutableList(): MutableList<UByte> = this.toList().toMutableList()
@ExperimentalUnsignedTypes
public fun UShortArray.toMutableList(): MutableList<UShort> = this.toList().toMutableList()
@ExperimentalUnsignedTypes
public fun UIntArray.toMutableList(): MutableList<UInt> = this.toList().toMutableList()
@ExperimentalUnsignedTypes
public fun ULongArray.toMutableList(): MutableList<ULong> = this.toList().toMutableList()

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UByteArray.slice(indices: IntRange): List<UByte> {
    if (indices.isEmpty()) return emptyList()
    return copyOfRange(indices.start, indices.endInclusive + 1).asList()
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UShortArray.slice(indices: IntRange): List<UShort> {
    if (indices.isEmpty()) return emptyList()
    return copyOfRange(indices.start, indices.endInclusive + 1).asList()
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UIntArray.slice(indices: IntRange): List<UInt> {
    if (indices.isEmpty()) return emptyList()
    return copyOfRange(indices.start, indices.endInclusive + 1).asList()
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun ULongArray.slice(indices: IntRange): List<ULong> {
    if (indices.isEmpty()) return emptyList()
    return copyOfRange(indices.start, indices.endInclusive + 1).asList()
}

@ExperimentalUnsignedTypes
public fun UByteArray.asList(): List<UByte> = __kkUByteArrayAsList(this)
@ExperimentalUnsignedTypes
public fun UShortArray.asList(): List<UShort> = __kkUShortArrayAsList(this)
@ExperimentalUnsignedTypes
public fun UIntArray.asList(): List<UInt> = __kkUIntArrayAsList(this)
@ExperimentalUnsignedTypes
public fun ULongArray.asList(): List<ULong> = __kkULongArrayAsList(this)

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UByteArray.drop(n: Int): List<UByte> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().takeLast(size - n)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UShortArray.drop(n: Int): List<UShort> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().takeLast(size - n)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UIntArray.drop(n: Int): List<UInt> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().takeLast(size - n)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun ULongArray.drop(n: Int): List<ULong> {
    require(n >= 0) { "Requested element count $n is less than zero." }
    if (n >= size) return emptyList()
    return asList().takeLast(size - n)
}

@ExperimentalUnsignedTypes
public fun UByteArray.asIterable(): Iterable<UByte> = this.asList()
@ExperimentalUnsignedTypes
public fun UShortArray.asIterable(): Iterable<UShort> = this.asList()
@ExperimentalUnsignedTypes
public fun UIntArray.asIterable(): Iterable<UInt> = this.asList()
@ExperimentalUnsignedTypes
public fun ULongArray.asIterable(): Iterable<ULong> = this.asList()

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
@OptIn(ExperimentalContracts::class)
public inline fun UByteArray.getOrElse(index: Int, defaultValue: (Int) -> UByte): UByte {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    return if (index >= 0 && index < size) this[index] else defaultValue(index)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
@OptIn(ExperimentalContracts::class)
public inline fun UShortArray.getOrElse(index: Int, defaultValue: (Int) -> UShort): UShort {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    return if (index >= 0 && index < size) this[index] else defaultValue(index)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
@OptIn(ExperimentalContracts::class)
public inline fun UIntArray.getOrElse(index: Int, defaultValue: (Int) -> UInt): UInt {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    return if (index >= 0 && index < size) this[index] else defaultValue(index)
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
@kotlin.internal.InlineOnly
@OptIn(ExperimentalContracts::class)
public inline fun ULongArray.getOrElse(index: Int, defaultValue: (Int) -> ULong): ULong {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    return if (index >= 0 && index < size) this[index] else defaultValue(index)
}

@ExperimentalUnsignedTypes
public fun UByteArray.random(): UByte = random(Random.Default)

@ExperimentalUnsignedTypes
public fun UByteArray.random(random: Random): UByte {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[random.nextInt(size)]
}

@ExperimentalUnsignedTypes
public fun UByteArray.randomOrNull(): UByte? = randomOrNull(Random.Default)

@ExperimentalUnsignedTypes
public fun UByteArray.randomOrNull(random: Random): UByte? {
    if (size == 0) return null
    return this[random.nextInt(size)]
}

@ExperimentalUnsignedTypes
public fun UShortArray.random(): UShort = random(Random.Default)

@ExperimentalUnsignedTypes
public fun UShortArray.random(random: Random): UShort {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[random.nextInt(size)]
}

@ExperimentalUnsignedTypes
public fun UShortArray.randomOrNull(): UShort? = randomOrNull(Random.Default)

@ExperimentalUnsignedTypes
public fun UShortArray.randomOrNull(random: Random): UShort? {
    if (size == 0) return null
    return this[random.nextInt(size)]
}

@ExperimentalUnsignedTypes
public fun UIntArray.random(): UInt = random(Random.Default)

@ExperimentalUnsignedTypes
public fun UIntArray.random(random: Random): UInt {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[random.nextInt(size)]
}

@ExperimentalUnsignedTypes
public fun UIntArray.randomOrNull(): UInt? = randomOrNull(Random.Default)

@ExperimentalUnsignedTypes
public fun UIntArray.randomOrNull(random: Random): UInt? {
    if (size == 0) return null
    return this[random.nextInt(size)]
}

@ExperimentalUnsignedTypes
public fun ULongArray.random(): ULong = random(Random.Default)

@ExperimentalUnsignedTypes
public fun ULongArray.random(random: Random): ULong {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    return this[random.nextInt(size)]
}

@ExperimentalUnsignedTypes
public fun ULongArray.randomOrNull(): ULong? = randomOrNull(Random.Default)

@ExperimentalUnsignedTypes
public fun ULongArray.randomOrNull(random: Random): ULong? {
    if (size == 0) return null
    return this[random.nextInt(size)]
}

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UByteArray.takeLast(n: Int): List<UByte> = asList().takeLast(n)

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UShortArray.takeLast(n: Int): List<UShort> = asList().takeLast(n)

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UIntArray.takeLast(n: Int): List<UInt> = asList().takeLast(n)

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun ULongArray.takeLast(n: Int): List<ULong> = asList().takeLast(n)

@ExperimentalUnsignedTypes
public fun UByteArray.toSet(): Set<UByte> = asList().toSet()
@ExperimentalUnsignedTypes
public fun UShortArray.toSet(): Set<UShort> = asList().toSet()
@ExperimentalUnsignedTypes
public fun UIntArray.toSet(): Set<UInt> = asList().toSet()
@ExperimentalUnsignedTypes
public fun ULongArray.toSet(): Set<ULong> = asList().toSet()

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UByteArray.take(n: Int): List<UByte> = asList().take(n)

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UShortArray.take(n: Int): List<UShort> = asList().take(n)

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun UIntArray.take(n: Int): List<UInt> = asList().take(n)

@SinceKotlin("1.3")
@ExperimentalUnsignedTypes
public fun ULongArray.take(n: Int): List<ULong> = asList().take(n)
