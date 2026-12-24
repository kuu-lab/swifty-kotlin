@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public val ByteArray.indices: IntRange get() = IntRange(0, size - 1)
public val ShortArray.indices: IntRange get() = IntRange(0, size - 1)
public val LongArray.indices: IntRange get() = IntRange(0, size - 1)
public val FloatArray.indices: IntRange get() = IntRange(0, size - 1)
public val DoubleArray.indices: IntRange get() = IntRange(0, size - 1)
public val CharArray.indices: IntRange get() = IntRange(0, size - 1)
public val BooleanArray.indices: IntRange get() = IntRange(0, size - 1)

public val <T> Array<out T>.lastIndex: Int get() = size - 1
public val ByteArray.lastIndex: Int get() = size - 1
public val ShortArray.lastIndex: Int get() = size - 1
public val IntArray.lastIndex: Int get() = size - 1
public val LongArray.lastIndex: Int get() = size - 1
public val FloatArray.lastIndex: Int get() = size - 1
public val DoubleArray.lastIndex: Int get() = size - 1
public val CharArray.lastIndex: Int get() = size - 1
public val BooleanArray.lastIndex: Int get() = size - 1
