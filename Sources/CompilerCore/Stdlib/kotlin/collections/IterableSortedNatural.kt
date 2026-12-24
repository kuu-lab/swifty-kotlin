/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/common/src/generated/_Collections.kt.
 */

package kotlin.collections

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Iterable<T>.isSorted(): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    var previous = elements.next()
    while (elements.hasNext()) {
        val current = elements.next()
        if (previous > current) return false
        previous = current
    }
    return true
}

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Iterable<T>.isSortedDescending(): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    var previous = elements.next()
    while (elements.hasNext()) {
        val current = elements.next()
        if (current > previous) return false
        previous = current
    }
    return true
}

@SinceKotlin("2.4")
public fun <T> Iterable<T>.isSortedWith(comparator: Comparator<in T>): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    var previous = elements.next()
    while (elements.hasNext()) {
        val current = elements.next()
        if (comparator.compare(previous, current) > 0) return false
        previous = current
    }
    return true
}
