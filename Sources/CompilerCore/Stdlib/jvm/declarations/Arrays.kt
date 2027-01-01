package kotlin
import kotlin.collections.Collection
import kotlin.collections.Iterator
class Array<T> : Cloneable { val size: Int get() = 0; operator fun get(index: Int): T = null!!; operator fun set(index: Int, value: T) {} }
inline fun <reified T> arrayOf(vararg elements: T): Array<T> = null!!
inline fun <reified T> arrayOfNulls(size: Int): Array<T?> = null!!
inline fun <reified T> emptyArray(): Array<T> = null!!
class IntArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Int = null!!; operator fun set(index: Int, value: Int) {} }
fun intArrayOf(vararg elements: Int): IntArray = null!!
class LongArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Long = null!!; operator fun set(index: Int, value: Long) {} }
fun longArrayOf(vararg elements: Long): LongArray = null!!
class FloatArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Float = null!!; operator fun set(index: Int, value: Float) {} }
fun floatArrayOf(vararg elements: Float): FloatArray = null!!
class DoubleArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Double = null!!; operator fun set(index: Int, value: Double) {} }
fun doubleArrayOf(vararg elements: Double): DoubleArray = null!!
class BooleanArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Boolean = null!!; operator fun set(index: Int, value: Boolean) {} }
fun booleanArrayOf(vararg elements: Boolean): BooleanArray = null!!
class CharArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Char = null!!; operator fun set(index: Int, value: Char) {} }
fun charArrayOf(vararg elements: Char): CharArray = null!!
class ByteArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Byte = null!!; operator fun set(index: Int, value: Byte) {} }
fun byteArrayOf(vararg elements: Byte): ByteArray = null!!
class ShortArray(size: Int) : Cloneable { val size: Int get() = 0; operator fun get(index: Int): Short = null!!; operator fun set(index: Int, value: Short) {} }
fun shortArrayOf(vararg elements: Short): ShortArray = null!!
class UIntArray(size: Int): Collection<kotlin.UInt> {
    override val size: Int get() = 0
    operator fun get(index: Int): UInt = null!!
    operator fun set(index: Int, value: UInt) {}

    // Keep the direct inline implementation but retain the normal interface bridge.
    final override inline fun isEmpty(): Boolean = this.size == 0
    override fun contains(element: UInt): Boolean = null!!
    override fun containsAll(elements: Collection<UInt>): Boolean = null!!
    override operator fun iterator(): Iterator<UInt> = null!!
}
fun uintArrayOf(vararg elements: UInt): UIntArray = null!!
class ULongArray(size: Int): Collection<kotlin.ULong> {
    override val size: Int get() = 0
    operator fun get(index: Int): ULong = null!!
    operator fun set(index: Int, value: ULong) {}

    // Keep the direct inline implementation but retain the normal interface bridge.
    final override inline fun isEmpty(): Boolean = this.size == 0
    override fun contains(element: ULong): Boolean = null!!
    override fun containsAll(elements: Collection<ULong>): Boolean = null!!
    override operator fun iterator(): Iterator<ULong> = null!!
}
fun ulongArrayOf(vararg elements: ULong): ULongArray = null!!
class UByteArray(size: Int): Collection<kotlin.UByte> {
    override val size: Int get() = 0
    operator fun get(index: Int): UByte = null!!
    operator fun set(index: Int, value: UByte) {}

    // Keep the direct inline implementation but retain the normal interface bridge.
    final override inline fun isEmpty(): Boolean = this.size == 0
    override fun contains(element: UByte): Boolean = null!!
    override fun containsAll(elements: Collection<UByte>): Boolean = null!!
    override operator fun iterator(): Iterator<UByte> = null!!
}
fun ubyteArrayOf(vararg elements: UByte): UByteArray = null!!
class UShortArray(size: Int): Collection<kotlin.UShort> {
    override val size: Int get() = 0
    operator fun get(index: Int): UShort = null!!
    operator fun set(index: Int, value: UShort) {}

    // Keep the direct inline implementation but retain the normal interface bridge.
    final override inline fun isEmpty(): Boolean = this.size == 0
    override fun contains(element: UShort): Boolean = null!!
    override fun containsAll(elements: Collection<UShort>): Boolean = null!!
    override operator fun iterator(): Iterator<UShort> = null!!
}
fun ushortArrayOf(vararg elements: UShort): UShortArray = null!!
