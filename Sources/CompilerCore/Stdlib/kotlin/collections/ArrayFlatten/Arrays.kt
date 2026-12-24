/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/src/kotlin/collections/Arrays.kt.
 */

package kotlin.collections

public fun <T> Array<out Array<out T>>.flatten(): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        for (nestedElement in element) result.add(nestedElement)
    }
    return result
}
