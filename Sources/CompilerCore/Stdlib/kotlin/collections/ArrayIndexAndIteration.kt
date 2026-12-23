package kotlin.collections

public inline fun <T> Array<out T>.isEmpty(): Boolean = this.size == 0

public fun <T> Array<out T>.lastIndex(): Int = this.size - 1

public fun <T> Array<out T>.indices(): IntRange = 0..this.lastIndex()

public inline fun IntArray.isEmpty(): Boolean = this.size == 0

public fun IntArray.lastIndex(): Int = this.size - 1

public fun IntArray.indices(): IntRange = 0..this.lastIndex()

public inline fun LongArray.isEmpty(): Boolean = this.size == 0

public fun LongArray.lastIndex(): Int = this.size - 1

public fun LongArray.indices(): IntRange = 0..this.lastIndex()

public fun ByteArray.lastIndex(): Int = this.size - 1

public fun ByteArray.indices(): IntRange = 0..this.lastIndex()

public inline fun ShortArray.isEmpty(): Boolean = this.size == 0

public fun ShortArray.lastIndex(): Int = this.size - 1

public fun ShortArray.indices(): IntRange = 0..this.lastIndex()

public fun ByteArray.isEmpty(): Boolean = this.size == 0

public inline fun CharArray.isEmpty(): Boolean = this.size == 0

public fun CharArray.lastIndex(): Int = this.size - 1

public fun CharArray.indices(): IntRange = 0..this.lastIndex()

public inline fun BooleanArray.isEmpty(): Boolean = this.size == 0

public fun BooleanArray.lastIndex(): Int = this.size - 1

public fun BooleanArray.indices(): IntRange = 0..this.lastIndex()

public inline fun FloatArray.isEmpty(): Boolean = this.size == 0

public fun FloatArray.lastIndex(): Int = this.size - 1

public fun FloatArray.indices(): IntRange = 0..this.lastIndex()

public inline fun DoubleArray.isEmpty(): Boolean = this.size == 0

public fun DoubleArray.lastIndex(): Int = this.size - 1

public fun DoubleArray.indices(): IntRange = 0..this.lastIndex()

public operator fun <T> Array<out T>.iterator(): Iterator<T> {
    val array = this
    return object : Iterator<T> {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun next(): T {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public operator fun IntArray.iterator(): IntIterator {
    val array = this
    return object : IntIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextInt(): Int {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public fun IntArray.asSequence(): Sequence<Int> {
    if (this.size == 0) return emptySequence<Int>()
    val source = this
    return Sequence { source.iterator() }
}

public operator fun LongArray.iterator(): LongIterator {
    val array = this
    return object : LongIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextLong(): Long {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public fun LongArray.asSequence(): Sequence<Long> {
    if (this.size == 0) return emptySequence<Long>()
    val source = this
    return Sequence { source.iterator() }
}

public operator fun ByteArray.iterator(): ByteIterator {
    val array = this
    return object : ByteIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextByte(): Byte {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public operator fun ShortArray.iterator(): ShortIterator {
    val array = this
    return object : ShortIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextShort(): Short {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public operator fun BooleanArray.iterator(): BooleanIterator {
    val array = this
    return object : BooleanIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextBoolean(): Boolean {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public operator fun CharArray.iterator(): CharIterator {
    val array = this
    return object : CharIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextChar(): Char {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public operator fun DoubleArray.iterator(): DoubleIterator {
    val array = this
    return object : DoubleIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextDouble(): Double {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public operator fun FloatArray.iterator(): FloatIterator {
    val array = this
    return object : FloatIterator() {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun nextFloat(): Float {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

@ExperimentalUnsignedTypes
public operator fun UByteArray.iterator(): Iterator<UByte> {
    val array = this
    return object : Iterator<UByte> {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun next(): UByte {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

@ExperimentalUnsignedTypes
public operator fun UShortArray.iterator(): Iterator<UShort> {
    val array = this
    return object : Iterator<UShort> {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun next(): UShort {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

@ExperimentalUnsignedTypes
public operator fun UIntArray.iterator(): Iterator<UInt> {
    val array = this
    return object : Iterator<UInt> {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun next(): UInt {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

@ExperimentalUnsignedTypes
public operator fun ULongArray.iterator(): Iterator<ULong> {
    val array = this
    return object : Iterator<ULong> {
        private var index = 0

        override fun hasNext(): Boolean = index < array.size

        override fun next(): ULong {
            if (!hasNext()) throw NoSuchElementException()
            return array[index++]
        }
    }
}

public fun <T> Array<out T>.withIndex(): Iterable<IndexedValue<T>> {
    val array = this
    return object : Iterable<IndexedValue<T>> {
        override fun iterator(): Iterator<IndexedValue<T>> = IndexingIterator(array.iterator())
    }
}

public fun IntArray.withIndex(): Iterable<IndexedValue<Int>> {
    val array = this
    return object : Iterable<IndexedValue<Int>> {
        override fun iterator(): Iterator<IndexedValue<Int>> = IndexingIterator(array.iterator())
    }
}

public fun LongArray.withIndex(): Iterable<IndexedValue<Long>> {
    val array = this
    return object : Iterable<IndexedValue<Long>> {
        override fun iterator(): Iterator<IndexedValue<Long>> = IndexingIterator(array.iterator())
    }
}

public fun ByteArray.withIndex(): Iterable<IndexedValue<Byte>> {
    val array = this
    return object : Iterable<IndexedValue<Byte>> {
        override fun iterator(): Iterator<IndexedValue<Byte>> = IndexingIterator(array.iterator())
    }
}

public fun ShortArray.withIndex(): Iterable<IndexedValue<Short>> {
    val array = this
    return object : Iterable<IndexedValue<Short>> {
        override fun iterator(): Iterator<IndexedValue<Short>> = IndexingIterator(array.iterator())
    }
}

@ExperimentalUnsignedTypes
public fun UByteArray.withIndex(): Iterable<IndexedValue<UByte>> {
    val array = this
    return object : Iterable<IndexedValue<UByte>> {
        override fun iterator(): Iterator<IndexedValue<UByte>> = IndexingIterator(array.iterator())
    }
}

@ExperimentalUnsignedTypes
public fun UShortArray.withIndex(): Iterable<IndexedValue<UShort>> {
    val array = this
    return object : Iterable<IndexedValue<UShort>> {
        override fun iterator(): Iterator<IndexedValue<UShort>> = IndexingIterator(array.iterator())
    }
}

@ExperimentalUnsignedTypes
public fun UIntArray.withIndex(): Iterable<IndexedValue<UInt>> {
    val array = this
    return object : Iterable<IndexedValue<UInt>> {
        override fun iterator(): Iterator<IndexedValue<UInt>> = IndexingIterator(array.iterator())
    }
}

@ExperimentalUnsignedTypes
public fun ULongArray.withIndex(): Iterable<IndexedValue<ULong>> {
    val array = this
    return object : Iterable<IndexedValue<ULong>> {
        override fun iterator(): Iterator<IndexedValue<ULong>> = IndexingIterator(array.iterator())
    }
}

public operator fun IntArray.component1(): Int = this[0]

public operator fun IntArray.component2(): Int = this[1]

public operator fun IntArray.component3(): Int = this[2]

public operator fun IntArray.component4(): Int = this[3]

public operator fun IntArray.component5(): Int = this[4]

public operator fun LongArray.component1(): Long = this[0]

public operator fun LongArray.component2(): Long = this[1]

public operator fun LongArray.component3(): Long = this[2]

public operator fun LongArray.component4(): Long = this[3]

public operator fun LongArray.component5(): Long = this[4]

public operator fun ShortArray.component1(): Short = this[0]

public operator fun ShortArray.component2(): Short = this[1]

public operator fun ShortArray.component3(): Short = this[2]

public operator fun ShortArray.component4(): Short = this[3]

public operator fun ShortArray.component5(): Short = this[4]

public operator fun ByteArray.component1(): Byte = this[0]

public operator fun ByteArray.component2(): Byte = this[1]

public operator fun ByteArray.component3(): Byte = this[2]

public operator fun ByteArray.component4(): Byte = this[3]

public operator fun ByteArray.component5(): Byte = this[4]

public operator fun CharArray.component1(): Char = this[0]

public operator fun CharArray.component2(): Char = this[1]

public operator fun CharArray.component3(): Char = this[2]

public operator fun CharArray.component4(): Char = this[3]

public operator fun CharArray.component5(): Char = this[4]

public operator fun BooleanArray.component1(): Boolean = this[0]

public operator fun BooleanArray.component2(): Boolean = this[1]

public operator fun BooleanArray.component3(): Boolean = this[2]

public operator fun BooleanArray.component4(): Boolean = this[3]

public operator fun BooleanArray.component5(): Boolean = this[4]

public operator fun FloatArray.component1(): Float = this[0]

public operator fun FloatArray.component2(): Float = this[1]

public operator fun FloatArray.component3(): Float = this[2]

public operator fun FloatArray.component4(): Float = this[3]

public operator fun FloatArray.component5(): Float = this[4]

public operator fun DoubleArray.component1(): Double = this[0]

public operator fun DoubleArray.component2(): Double = this[1]

public operator fun DoubleArray.component3(): Double = this[2]

public operator fun DoubleArray.component4(): Double = this[3]

public operator fun DoubleArray.component5(): Double = this[4]

public operator fun <T> Array<out T>.component1(): T = this[0]

public operator fun <T> Array<out T>.component2(): T = this[1]

public operator fun <T> Array<out T>.component3(): T = this[2]

public operator fun <T> Array<out T>.component4(): T = this[3]

public operator fun <T> Array<out T>.component5(): T = this[4]

public operator fun UIntArray.component1(): UInt = this[0]

public operator fun UIntArray.component2(): UInt = this[1]

public operator fun UIntArray.component3(): UInt = this[2]

public operator fun UIntArray.component4(): UInt = this[3]

public operator fun UIntArray.component5(): UInt = this[4]

public operator fun ULongArray.component1(): ULong = this[0]

public operator fun ULongArray.component2(): ULong = this[1]

public operator fun ULongArray.component3(): ULong = this[2]

public operator fun ULongArray.component4(): ULong = this[3]

public operator fun ULongArray.component5(): ULong = this[4]

public operator fun UShortArray.component1(): UShort = this[0]

public operator fun UShortArray.component2(): UShort = this[1]

public operator fun UShortArray.component3(): UShort = this[2]

public operator fun UShortArray.component4(): UShort = this[3]

public operator fun UShortArray.component5(): UShort = this[4]

public operator fun UByteArray.component1(): UByte = this[0]

public operator fun UByteArray.component2(): UByte = this[1]

public operator fun UByteArray.component3(): UByte = this[2]

public operator fun UByteArray.component4(): UByte = this[3]

public operator fun UByteArray.component5(): UByte = this[4]
