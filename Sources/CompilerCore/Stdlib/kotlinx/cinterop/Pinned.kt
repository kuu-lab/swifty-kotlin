/*
 * Copyright 2010-2023 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Use of this source code is governed by the Apache 2.0 license that can be found in the license/LICENSE.txt file.
 *
 * API member signatures from Kotlin v2.4.20,
 * kotlin-native/Interop/Runtime/src/native/kotlin/kotlinx/cinterop/Pinning.kt.
 */
@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

/** A value held in place by the native runtime. Instances are supplied by pin(). */
public class Pinned<T : Any> private constructor() {
    // KSwiftK runtime owns the pinned handle and its object; keep direct
    // member bindings rather than duplicating object state in Kotlin.
    @kotlin.internal.KsSymbolName("kk_pinned_get")
    public external fun get(): T

    @kotlin.internal.KsSymbolName("kk_unpin_object")
    public external fun unpin(): Unit
}

// The public inline factory has the same contract as Kotlin/Native's pin().
// Its published internal bridge uses the runtime's independent pin handle.
@PublishedApi
@kotlin.internal.KsSymbolName("kk_pin_object")
internal external fun <T : Any> __kkPinObject(value: T): Pinned<T>

@Suppress("NOTHING_TO_INLINE")
public inline fun <T : Any> T.pin(): Pinned<T> = __kkPinObject(this)
