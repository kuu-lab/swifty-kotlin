/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib core/builtins/native/kotlin/Comparable.kt.
 */

package kotlin

import kotlin.internal.KsSymbolName

public interface Comparable<in T> {
    // Kotlin permits infix syntax on this builtin contract and its overrides.
    @KsSymbolName("__kk_comparable_compareTo")
    public external infix operator fun compareTo(other: T): Int
}
