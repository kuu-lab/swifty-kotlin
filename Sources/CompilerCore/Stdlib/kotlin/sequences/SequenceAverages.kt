@file:kotlin.jvm.JvmName("SequencesKt")

package kotlin.sequences

// KUU-1413: Iterate once with Double accumulation and NaN on empty input,
// preserving the overflow check before dividing the running sum.
private fun checkSequenceAverageCountOverflow(count: Int): Int {
    if (count < 0) throw ArithmeticException("Count overflow has happened.")
    return count
}

@kotlin.jvm.JvmName("averageOfByte")
public fun Sequence<Byte>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfShort")
public fun Sequence<Short>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfInt")
public fun Sequence<Int>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        if (count < 0) throw ArithmeticException("Count overflow has happened.")
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfLong")
public fun Sequence<Long>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfFloat")
public fun Sequence<Float>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}

@kotlin.jvm.JvmName("averageOfDouble")
public fun Sequence<Double>.average(): Double {
    var sum: Double = 0.0
    var count: Int = 0
    for (element in this) {
        sum += element
        count += 1
        checkSequenceAverageCountOverflow(count)
    }
    return if (count == 0) Double.NaN else sum / count
}
