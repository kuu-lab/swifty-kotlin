/*
 * Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/common/src/generated/_Collections.kt.
 */

package kotlin.collections

@SinceKotlin("2.4")
public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Iterable<T>.isSortedBy(selector: (T) -> R?): Boolean =
    iterator().isSortedBySelector(descending = false, selector = selector)

@SinceKotlin("2.4")
public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Iterable<T>.isSortedByDescending(selector: (T) -> R?): Boolean =
    iterator().isSortedBySelector(descending = true, selector = selector)
