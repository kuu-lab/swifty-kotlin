@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public val ByteArray.indices: IntRange get() = IntRange(0, size - 1)
public val ShortArray.indices: IntRange get() = IntRange(0, size - 1)
public val LongArray.indices: IntRange get() = IntRange(0, size - 1)
public val FloatArray.indices: IntRange get() = IntRange(0, size - 1)
public val DoubleArray.indices: IntRange get() = IntRange(0, size - 1)
public val CharArray.indices: IntRange get() = IntRange(0, size - 1)
public val BooleanArray.indices: IntRange get() = IntRange(0, size - 1)
