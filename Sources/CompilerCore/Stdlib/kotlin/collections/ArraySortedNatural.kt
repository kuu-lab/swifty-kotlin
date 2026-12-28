/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/common/src/generated/_Arrays.kt.
 */

package kotlin.collections

import kotlin.comparisons.naturalOrder
import kotlin.comparisons.reverseOrder

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.isSorted(): Boolean {
    return isSortedWith(naturalOrder<T>())
}

@SinceKotlin("2.4")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.isSortedDescending(): Boolean {
    return isSortedWith(reverseOrder<T>())
}
