/*
 * Copyright 2010-2025 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Use of this source code is governed by the Apache 2.0 license that can be found in the license/LICENSE.txt file.
 *
 * Declaration from Kotlin v2.4.20, libraries/stdlib/src/kotlin/annotations/VersionOverloads.kt.
 */

package kotlin

@Target(AnnotationTarget.VALUE_PARAMETER)
@MustBeDocumented
@SinceKotlin("2.3")
@ExperimentalVersionOverloading
public annotation class IntroducedAt(val version: String)
