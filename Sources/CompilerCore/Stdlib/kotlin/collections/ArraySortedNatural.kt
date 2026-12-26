/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/common/src/generated/_Arrays.kt.
 */

package kotlin.collections

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.isSorted(): Boolean {
    var index = 1
    while (index < size) {
        val previous = this[index - 1]
        val current = this[index]
        if (previous > current) return false
        index += 1
    }
    return true
}

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.isSortedDescending(): Boolean {
    var index = 1
    while (index < size) {
        val previous = this[index - 1]
        val current = this[index]
        if (current > previous) return false
        index += 1
    }
    return true
}
