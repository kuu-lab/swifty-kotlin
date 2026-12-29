@file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

package kotlin.ranges

import kotlin.collections.throwCountOverflow
import kotlin.internal.KsSymbolName
import kotlin.native.NoInline
import kotlin.random.Random

// MIGRATION-RANGE-002: LongRange higher-order functions, moved verbatim from RangeHOF.kt.

// KSP-1287: Kotlin exposes exact LongRange overloads for the other signed
// primitive integer types; widening preserves their values before membership.
@kotlin.internal.InlineOnly
public inline operator fun LongRange.contains(value: Byte): Boolean =
    this.contains(value.toLong())

@kotlin.internal.InlineOnly
public inline operator fun LongRange.contains(value: Int): Boolean =
    this.contains(value.toLong())

@kotlin.internal.InlineOnly
public inline operator fun LongRange.contains(value: Short): Boolean =
    this.contains(value.toLong())

public inline fun LongRange.forEach(action: (Long) -> Unit) {
    for (element in this) { action(element) }
}

public inline fun <R> LongRange.map(transform: (Long) -> R): List<R> {
    val result = mutableListOf<R>()
    for (element in this) { result.add(transform(element)) }
    return result
}

public fun LongRange.filter(predicate: (Long) -> Boolean): List<Long> {
    val result = mutableListOf<Long>()
    for (element in this) { if (predicate(element)) result.add(element) }
    return result
}

public fun LongRange.toList(): List<Long> {
    val result = mutableListOf<Long>()
    val stride = step
    if (stride > 0L) {
        var current = first
        val end = last
        while (current <= end) {
            result.add(current)
            if (current == end) break
            current += stride
        }
    } else if (stride < 0L) {
        var current = first
        val end = last
        while (current >= end) {
            result.add(current)
            if (current == end) break
            current += stride
        }
    }
    return result
}

public fun LongRange.take(n: Int): List<Long> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    if (n == 0) return emptyList()
    val result = mutableListOf<Long>()
    var count = 0
    for (element in this) {
        result.add(element)
        count++
        if (count == n) break
    }
    return result
}

public fun LongRange.drop(n: Int): List<Long> {
    if (n < 0) throw IllegalArgumentException("Requested element count $n is less than zero.")
    val result = mutableListOf<Long>()
    val stride = step
    if (stride == 0L) return result
    val start = first
    val end = last
    val forward = stride > 0L
    if (forward && start > end || !forward && start < end) return result

    // The distance between signed endpoints can fill all 64 unsigned bits.
    // Bound the skip by the quotient before multiplying its magnitude.
    val distance = if (forward) end.toULong() - start.toULong() else start.toULong() - end.toULong()
    val magnitude = if (forward) stride.toULong() else 0uL - stride.toULong()
    val skipped = n.toULong()
    if (skipped > distance / magnitude) return result
    val offset = skipped * magnitude
    var current = if (forward) (start.toULong() + offset).toLong() else (start.toULong() - offset).toLong()

    // Retain the progression iterator's signed wrap and endpoint checks.
    while (true) {
        result.add(current)
        val next = current + stride
        if (forward) {
            if (next <= current || next > end) break
        } else {
            if (next >= current || next < end) break
        }
        current = next
    }
    return result
}

public fun LongRange.sorted(): List<Long> {
    val elements = toList()
    return if (step < 0L) elements.reversed() else elements
}

public fun LongRange.average(): Double {
    var sum = 0.0
    var count = 0
    for (element in this) {
        sum += element
        count++
    }
    return if (count > 0) sum / count else 0.0 / 0.0
}

public fun LongRange.count(): Int {
    val first = first.toLong()
    val last = last.toLong()
    val step = step.toLong()
    if (step > 0) {
        if (first > last) return 0
    } else if (step < 0) {
        if (first < last) return 0
    } else {
        return 0
    }
    // The signed bounds may span more than Long.MAX_VALUE.
    val lastIndex = if (step > 0) {
        (last.toULong() - first.toULong()) / step.toULong()
    } else {
        (first.toULong() - last.toULong()) / (-step).toULong()
    }
    if (lastIndex >= Int.MAX_VALUE.toULong()) throwCountOverflow()
    return lastIndex.toInt() + 1
}

@KsSymbolName("__kk_range_sum")
public fun LongRange.sum(): Long {
    var sum = 0L
    for (element in this) {
        sum += element
    }
    return sum
}

@KsSymbolName("__kk_range_reversed")
public external fun LongRange.reversed(): LongProgression

