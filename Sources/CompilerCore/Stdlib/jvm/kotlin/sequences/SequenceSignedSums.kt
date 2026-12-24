@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

@kotlin.jvm.JvmName("sumOfByte")
public fun Sequence<Byte>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfShort")
public fun Sequence<Short>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfInt")
public fun Sequence<Int>.sum(): Int {
    var sum = 0
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfLong")
public fun Sequence<Long>.sum(): Long {
    var sum = 0L
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfFloat")
public fun Sequence<Float>.sum(): Float {
    var sum = 0.0f
    for (element in this) sum += element
    return sum
}

@kotlin.jvm.JvmName("sumOfDouble")
public fun Sequence<Double>.sum(): Double {
    var sum = 0.0
    for (element in this) sum += element
    return sum
}
