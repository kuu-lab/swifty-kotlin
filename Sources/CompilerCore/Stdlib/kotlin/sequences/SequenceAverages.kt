@file:kotlin.jvm.JvmName("SequencesKt")

package kotlin.sequences

import kotlin.collections.average as iterableAverage

@kotlin.jvm.JvmName("averageOfByte")
public fun Sequence<Byte>.average(): Double = asIterable().iterableAverage()

@kotlin.jvm.JvmName("averageOfShort")
public fun Sequence<Short>.average(): Double = asIterable().iterableAverage()

@kotlin.jvm.JvmName("averageOfInt")
public fun Sequence<Int>.average(): Double = asIterable().iterableAverage()

@kotlin.jvm.JvmName("averageOfLong")
public fun Sequence<Long>.average(): Double = asIterable().iterableAverage()

@kotlin.jvm.JvmName("averageOfFloat")
public fun Sequence<Float>.average(): Double = asIterable().iterableAverage()

@kotlin.jvm.JvmName("averageOfDouble")
public fun Sequence<Double>.average(): Double = asIterable().iterableAverage()
