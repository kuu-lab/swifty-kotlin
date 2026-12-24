/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/common/src/generated/_Arrays.kt.
 */

package kotlin.collections

@SinceKotlin("2.4")
public fun <T> Array<out T>.isSortedWith(comparator: Comparator<in T>): Boolean {
    var index = 1
    while (index < size) {
        if (comparator.compare(this[index - 1], this[index]) > 0) return false
        index += 1
    }
    return true
}
