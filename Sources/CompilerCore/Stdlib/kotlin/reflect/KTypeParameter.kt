/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/src/kotlin/reflect/KTypeParameter.kt.
 */

package kotlin.reflect

// KSP-1323/KSP-1333: Concrete implementations dispatch the abstract
// properties through the interface itable.

public interface KTypeParameter : KClassifier {
    public val name: String

    // Keep the projection encoded by compiler-produced reflection metadata.
    public val upperBounds: List<out KType>

    public val variance: KVariance

    public val isReified: Boolean
}
