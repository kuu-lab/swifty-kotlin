/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License 2.0.
 *
 * Derived from kotlin-stdlib <libraries/stdlib/src/kotlin/annotation/Annotations.kt>.
 */

package kotlin.annotation

import kotlin.enums.enumEntries

public val AnnotationTarget.entries: kotlin.enums.EnumEntries<AnnotationTarget>
    get() = enumEntries<AnnotationTarget>()

public val AnnotationRetention.entries: kotlin.enums.EnumEntries<AnnotationRetention>
    get() = enumEntries<AnnotationRetention>()
