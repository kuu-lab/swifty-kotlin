package kotlin.collections

@kotlin.jvm.JvmName("sumOfByte")
public fun Array<out Byte>.sum(): Int = asIterable().sum()

@kotlin.jvm.JvmName("averageOfByte")
public fun Array<out Byte>.average(): Double = asIterable().average()

@kotlin.jvm.JvmName("sumOfShort")
public fun Array<out Short>.sum(): Int = asIterable().sum()

@kotlin.jvm.JvmName("averageOfShort")
public fun Array<out Short>.average(): Double = asIterable().average()

@kotlin.jvm.JvmName("sumOfInt")
public fun Array<out Int>.sum(): Int = asIterable().sum()

@kotlin.jvm.JvmName("averageOfInt")
public fun Array<out Int>.average(): Double = asIterable().average()

@kotlin.jvm.JvmName("sumOfLong")
public fun Array<out Long>.sum(): Long = asIterable().sum()

@kotlin.jvm.JvmName("averageOfLong")
public fun Array<out Long>.average(): Double = asIterable().average()

@kotlin.jvm.JvmName("sumOfFloat")
public fun Array<out Float>.sum(): Float = asIterable().sum()

@kotlin.jvm.JvmName("averageOfFloat")
public fun Array<out Float>.average(): Double = asIterable().average()

@kotlin.jvm.JvmName("sumOfDouble")
public fun Array<out Double>.sum(): Double = asIterable().sum()

@kotlin.jvm.JvmName("averageOfDouble")
public fun Array<out Double>.average(): Double = asIterable().average()
