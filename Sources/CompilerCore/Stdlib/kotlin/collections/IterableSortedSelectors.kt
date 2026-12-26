/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/common/src/generated/_Collections.kt.
 */

package kotlin.collections

import kotlin.comparisons.compareValues

@SinceKotlin("2.4")
public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Iterable<T>.isSortedBy(selector: (T) -> R?): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    val first = elements.next()
    if (!elements.hasNext()) return true
    var previous = selector(first)
    while (elements.hasNext()) {
        val current = selector(elements.next())
        if (compareValues(previous, current) > 0) return false
        previous = current
    }
    return true
}

@SinceKotlin("2.4")
public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Iterable<T>.isSortedByDescending(selector: (T) -> R?): Boolean {
    val elements = iterator()
    if (!elements.hasNext()) return true
    val first = elements.next()
    if (!elements.hasNext()) return true
    var previous = selector(first)
    while (elements.hasNext()) {
        val current = selector(elements.next())
        if (compareValues(previous, current) < 0) return false
        previous = current
    }
    return true
}
