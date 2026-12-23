/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/jvm/src/kotlin/reflect/KParameter.kt.
 */

package kotlin.reflect

import kotlin.internal.KsSymbolName

// The runtime KParameter box supplies these properties. Linked declarations
// use ordinary external property reads; the remaining getters still use the
// legacy member-access fast path.

public interface KParameter : KAnnotatedElement {
    public val index: Int

    @KsSymbolName("__kk_kparameter_get_name")
    public val name: String?

    /**
     * For a `vararg` parameter, this is the type of the corresponding array,
     * not the individual element.
     */
    public val type: KType

    public val kind: Kind

    public enum class Kind {
        INSTANCE,

        @ExperimentalContextParameters
        CONTEXT,

        EXTENSION_RECEIVER,

        VALUE,
    }

    public val isOptional: Boolean

    @SinceKotlin("1.1")
    public val isVararg: Boolean
}
