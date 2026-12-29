/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/jvm/src/kotlin/reflect/KParameter.kt.
 */

package kotlin.reflect

import kotlin.internal.KsSymbolName

// The runtime KParameter box supplies the linked metadata through
// ordinary external property reads.

public interface KParameter : KAnnotatedElement {
    @KsSymbolName("__kk_kparameter_get_index")
    public val index: Int

    @KsSymbolName("__kk_kparameter_get_name")
    public val name: String?

    /**
     * For a `vararg` parameter, this is the type of the corresponding array,
     * not the individual element.
     */
    @KsSymbolName("__kk_kparameter_get_type")
    public val type: KType

    @KsSymbolName("__kk_kparameter_get_kind")
    public val kind: Kind

    public enum class Kind {
        INSTANCE,

        @ExperimentalContextParameters
        CONTEXT,

        EXTENSION_RECEIVER,

        VALUE,
    }

    @KsSymbolName("__kk_kparameter_is_optional")
    public val isOptional: Boolean

    @SinceKotlin("1.1")
    @KsSymbolName("__kk_kparameter_is_vararg")
    public val isVararg: Boolean
}
