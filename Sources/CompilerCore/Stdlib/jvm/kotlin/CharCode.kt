/*
 * Copyright 2010-2021 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 * Derived from kotlin-stdlib commonMain/kotlin/CharCode.kt.
 */
package kotlin

@kotlin.internal.InlineOnly
public inline fun Char.toInt(): Int = this - '\u0000'

@SinceKotlin("1.5")
@kotlin.internal.InlineOnly
@Suppress("DEPRECATION")
@kotlin.internal.IntrinsicConstEvaluation
public inline val Char.code: Int get() = this.toInt()
