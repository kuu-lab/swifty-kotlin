/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/src/kotlin/collections/PrimitiveIterators.kt.
 */
package kotlin.collections

public abstract class ByteIterator : Iterator<Byte>, kotlin.jvm.internal.markers.KMappedMarker {
    public fun remove() { throw UnsupportedOperationException("Operation is not supported for read-only collection") }
    public abstract override operator fun hasNext(): Boolean
    public abstract fun nextByte(): Byte
    final override operator fun next(): Byte = nextByte()
    @kotlin.jvm.JvmName("next") public fun boxedNext(): Byte? = nextByte()
}

public abstract class ShortIterator : Iterator<Short>, kotlin.jvm.internal.markers.KMappedMarker {
    public fun remove() { throw UnsupportedOperationException("Operation is not supported for read-only collection") }
    public abstract override operator fun hasNext(): Boolean
    public abstract fun nextShort(): Short
    final override operator fun next(): Short = nextShort()
    @kotlin.jvm.JvmName("next") public fun boxedNext(): Short? = nextShort()
}

public abstract class FloatIterator : Iterator<Float>, kotlin.jvm.internal.markers.KMappedMarker {
    public fun remove() { throw UnsupportedOperationException("Operation is not supported for read-only collection") }
    public abstract override operator fun hasNext(): Boolean
    public abstract fun nextFloat(): Float
    final override operator fun next(): Float = nextFloat()
    @kotlin.jvm.JvmName("next") public fun boxedNext(): Float? = nextFloat()
}

public abstract class DoubleIterator : Iterator<Double>, kotlin.jvm.internal.markers.KMappedMarker {
    public fun remove() { throw UnsupportedOperationException("Operation is not supported for read-only collection") }
    public abstract override operator fun hasNext(): Boolean
    public abstract fun nextDouble(): Double
    final override operator fun next(): Double = nextDouble()
    @kotlin.jvm.JvmName("next") public fun boxedNext(): Double? = nextDouble()
}

public abstract class BooleanIterator : Iterator<Boolean>, kotlin.jvm.internal.markers.KMappedMarker {
    public fun remove() { throw UnsupportedOperationException("Operation is not supported for read-only collection") }
    public abstract override operator fun hasNext(): Boolean
    public abstract fun nextBoolean(): Boolean
    final override operator fun next(): Boolean = nextBoolean()
    @kotlin.jvm.JvmName("next") public fun boxedNext(): Boolean? = nextBoolean()
}
