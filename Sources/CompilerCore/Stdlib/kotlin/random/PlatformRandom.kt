package kotlin.random

import java.util.Random as JavaUtilRandom

private external fun __kk_random_seed_entropy(): Long

internal fun platformDefaultRandom(): Random = Random(__kk_random_seed_entropy())

public fun Random.nextInt(range: IntRange): Int {
    val first = range.first
    val last = range.last
    if (first > last) throw IllegalArgumentException("Random range is empty: $first..$last.")
    // Shift the half-open bounds down when the inclusive endpoint cannot
    // be incremented. The full domain needs the no-argument overload.
    return when {
        last < Int.MAX_VALUE -> nextInt(first, last + 1)
        first > Int.MIN_VALUE -> nextInt(first - 1, last) + 1
        else -> nextInt()
    }
}

public fun Random.nextLong(range: LongRange): Long {
    val first = range.first
    val last = range.last
    if (first > last) throw IllegalArgumentException("Random range is empty: $first..$last.")
    // Shift the half-open bounds down when the inclusive endpoint cannot
    // be incremented. The full domain needs the no-argument overload.
    return when {
        last < Long.MAX_VALUE -> nextLong(first, last + 1L)
        first > Long.MIN_VALUE -> nextLong(first - 1L, last) + 1L
        else -> nextLong()
    }
}

public fun java.util.Random.asKotlinRandom(): kotlin.random.Random = this.delegate

public fun Random.asJavaRandom(): java.util.Random = JavaUtilRandom(this)
