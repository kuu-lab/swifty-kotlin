/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/common/src/generated/_Arrays.kt.
 */

package kotlin.collections

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.isSorted(): Boolean {
    return isSortedWith(Comparator<T> { first, second -> first.compareTo(second) })
}

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.isSortedDescending(): Boolean {
    return isSortedWith(Comparator<T> { first, second -> second.compareTo(first) })
}
