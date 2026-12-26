/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/src/kotlin/random/URandom.kt.
 */

package kotlin.random

public fun Random.nextUInt(): UInt = nextInt().toUInt()

public fun Random.nextUInt(until: UInt): UInt = nextUInt(0u, until)

public fun Random.nextUInt(from: UInt, until: UInt): UInt {
    checkUIntRangeBounds(from, until)
    val signedFrom = from.toInt() xor Int.MIN_VALUE
    val signedUntil = until.toInt() xor Int.MIN_VALUE
    val signedResult = nextInt(signedFrom, signedUntil) xor Int.MIN_VALUE
    return signedResult.toUInt()
}

public fun Random.nextUInt(range: UIntRange): UInt {
    require(!range.isEmpty()) { "Cannot get random in empty range: $range" }
    return when {
        range.last < UInt.MAX_VALUE -> nextUInt(range.first, range.last + 1u)
        range.first > UInt.MIN_VALUE -> nextUInt(range.first - 1u, range.last) + 1u
        else -> nextUInt()
    }
}

public fun Random.nextULong(): ULong = nextLong().toULong()

public fun Random.nextULong(until: ULong): ULong = nextULong(0uL, until)

public fun Random.nextULong(from: ULong, until: ULong): ULong {
    checkULongRangeBounds(from, until)
    val signedFrom = from.toLong() xor Long.MIN_VALUE
    val signedUntil = until.toLong() xor Long.MIN_VALUE
    val signedResult = nextLong(signedFrom, signedUntil) xor Long.MIN_VALUE
    return signedResult.toULong()
}

public fun Random.nextULong(range: ULongRange): ULong {
    require(!range.isEmpty()) { "Cannot get random in empty range: $range" }
    return when {
        range.last < ULong.MAX_VALUE -> nextULong(range.first, range.last + 1uL)
        range.first > ULong.MIN_VALUE -> nextULong(range.first - 1uL, range.last) + 1uL
        else -> nextULong()
    }
}

@ExperimentalUnsignedTypes
public fun Random.nextUBytes(array: UByteArray): UByteArray {
    nextBytes(array.asByteArray())
    return array
}

@ExperimentalUnsignedTypes
public fun Random.nextUBytes(size: Int): UByteArray = nextBytes(size).asUByteArray()

@ExperimentalUnsignedTypes
public fun Random.nextUBytes(array: UByteArray, fromIndex: Int, toIndex: Int): UByteArray {
    nextBytes(array.asByteArray(), fromIndex, toIndex)
    return array
}

internal fun checkUIntRangeBounds(from: UInt, until: UInt) {
    val message = boundsErrorMessage(from, until)
    require(until > from) { message }
}

internal fun checkULongRangeBounds(from: ULong, until: ULong) {
    val message = boundsErrorMessage(from, until)
    require(until > from) { message }
}
