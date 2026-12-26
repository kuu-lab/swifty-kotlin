@file:kotlin.jvm.JvmName("StringsKt")

package kotlin.text

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("sumOfDouble")
@kotlin.internal.InlineOnly
public inline fun CharSequence.sumOf(selector: (Char) -> Double): Double {
    var sum = 0.0
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.4")
@kotlin.jvm.JvmName("sumOfInt")
@kotlin.internal.InlineOnly
public inline fun CharSequence.sumOf(selector: (Char) -> Int): Int {
    var sum = 0
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("sumOfLong")
@kotlin.internal.InlineOnly
public inline fun CharSequence.sumOf(selector: (Char) -> Long): Long {
    var sum = 0L
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.5")
@kotlin.jvm.JvmName("sumOfUInt")
@kotlin.internal.InlineOnly
public inline fun CharSequence.sumOf(selector: (Char) -> UInt): UInt {
    var sum = 0u
    for (element in this) sum += selector(element)
    return sum
}

@SinceKotlin("1.5")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("sumOfULong")
@kotlin.internal.InlineOnly
public inline fun CharSequence.sumOf(selector: (Char) -> ULong): ULong {
    var sum = 0uL
    for (element in this) sum += selector(element)
    return sum
}

inline fun <R> CharSequence.fold(initial: R, operation: (R, Char) -> R): R { var accumulator = initial; var i = 0; for (c in this) { accumulator = operation(accumulator, c); i++ }; return accumulator }
inline fun <R> CharSequence.foldIndexed(initial: R, operation: (Int, R, Char) -> R): R { var accumulator = initial; var i = 0; for (c in this) { accumulator = operation(i, accumulator, c); i++ }; return accumulator }
inline fun <R> CharSequence.foldRight(initial: R, operation: (Char, R) -> R): R { var accumulator = initial; var i = this.length - 1; while (i >= 0) { accumulator = operation(this[i], accumulator); i-- }; return accumulator }
inline fun <R> CharSequence.foldRightIndexed(initial: R, operation: (Int, Char, R) -> R): R { var accumulator = initial; var i = this.length - 1; while (i >= 0) { accumulator = operation(i, this[i], accumulator); i-- }; return accumulator }

@SinceKotlin("1.4")
inline fun <R> CharSequence.runningFold(initial: R, operation: (acc: R, Char) -> R): List<R> {
    if (length == 0) return listOf(initial)
    val result = java.util.ArrayList<R>(length + 1)
    result.add(initial)
    var accumulator = initial
    for (element in this) {
        accumulator = operation(accumulator, element)
        result.add(accumulator)
    }
    return result
}

@SinceKotlin("1.4")
inline fun <R> CharSequence.runningFoldIndexed(initial: R, operation: (index: Int, acc: R, Char) -> R): List<R> {
    if (length == 0) return listOf(initial)
    val result = java.util.ArrayList<R>(length + 1)
    result.add(initial)
    var accumulator = initial
    val end = length
    for (index in 0 until end) {
        accumulator = operation(index, accumulator, this[index])
        result.add(accumulator)
    }
    return result
}

@SinceKotlin("1.4")
inline fun <R> CharSequence.scan(initial: R, operation: (acc: R, Char) -> R): List<R> =
    runningFold(initial, operation)

@SinceKotlin("1.4")
inline fun <R> CharSequence.scanIndexed(initial: R, operation: (index: Int, acc: R, Char) -> R): List<R> =
    runningFoldIndexed(initial, operation)

inline fun CharSequence.reduce(operation: (Char, Char) -> Char): Char { if (this.length == 0) { throw UnsupportedOperationException("Empty char sequence can't be reduced.") }; val size = this.length; var accumulator = this[0]; var i = 1; while (i < size) { accumulator = operation(accumulator, this[i]); i++ }; return accumulator }
inline fun CharSequence.reduceOrNull(operation: (Char, Char) -> Char): Char? { if (this.length == 0) { return null }; val size = this.length; var accumulator = this[0]; var i = 1; while (i < size) { accumulator = operation(accumulator, this[i]); i++ }; return accumulator }
inline fun CharSequence.reduceIndexed(operation: (Int, Char, Char) -> Char): Char { if (this.length == 0) { throw UnsupportedOperationException("Empty char sequence can't be reduced.") }; val size = this.length; var accumulator = this[0]; var i = 1; while (i < size) { accumulator = operation(i, accumulator, this[i]); i++ }; return accumulator }
inline fun CharSequence.reduceIndexedOrNull(operation: (Int, Char, Char) -> Char): Char? { if (this.length == 0) { return null }; val size = this.length; var accumulator = this[0]; var i = 1; while (i < size) { accumulator = operation(i, accumulator, this[i]); i++ }; return accumulator }
inline fun CharSequence.reduceRight(operation: (Char, Char) -> Char): Char { if (this.length == 0) { throw UnsupportedOperationException("Empty char sequence can't be reduced.") }; val size = this.length; var accumulator = this[size - 1]; var i = size - 2; while (i >= 0) { accumulator = operation(this[i], accumulator); i-- }; return accumulator }
inline fun CharSequence.reduceRightOrNull(operation: (Char, Char) -> Char): Char? { if (this.length == 0) { return null }; val size = this.length; var accumulator = this[size - 1]; var i = size - 2; while (i >= 0) { accumulator = operation(this[i], accumulator); i-- }; return accumulator }
inline fun CharSequence.reduceRightIndexed(operation: (Int, Char, Char) -> Char): Char { if (this.length == 0) { throw UnsupportedOperationException("Empty char sequence can't be reduced.") }; val size = this.length; var accumulator = this[size - 1]; var i = size - 2; while (i >= 0) { accumulator = operation(i, this[i], accumulator); i-- }; return accumulator }
inline fun CharSequence.reduceRightIndexedOrNull(operation: (Int, Char, Char) -> Char): Char? { if (this.length == 0) { return null }; val size = this.length; var accumulator = this[size - 1]; var i = size - 2; while (i >= 0) { accumulator = operation(i, this[i], accumulator); i-- }; return accumulator }

@SinceKotlin("1.4")
inline fun CharSequence.runningReduce(operation: (acc: Char, Char) -> Char): List<Char> {
    if (length == 0) return emptyList()
    var accumulator = this[0]
    val result = java.util.ArrayList<Char>(length)
    result.add(accumulator)
    val end = length
    for (index in 1 until end) {
        accumulator = operation(accumulator, this[index])
        result.add(accumulator)
    }
    return result
}

@SinceKotlin("1.4")
inline fun CharSequence.runningReduceIndexed(operation: (index: Int, acc: Char, Char) -> Char): List<Char> {
    if (length == 0) return emptyList()
    var accumulator = this[0]
    val result = java.util.ArrayList<Char>(length)
    result.add(accumulator)
    val end = length
    for (index in 1 until end) {
        accumulator = operation(index, accumulator, this[index])
        result.add(accumulator)
    }
    return result
}
