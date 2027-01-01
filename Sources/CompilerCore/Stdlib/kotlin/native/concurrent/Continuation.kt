/*
 * Copyright 2010-2023 JetBrains s.r.o. Use of this source code is governed by the Apache 2.0 license
 * that can be found in the LICENSE file.
 *
 * Derived from kotlin-native/runtime/src/main/kotlin/kotlin/native/concurrent/Continuation.kt.
 */
@file:OptIn(ExperimentalForeignApi::class)

package kotlin.native.concurrent

import kotlin.experimental.ExperimentalNativeApi
import kotlin.internal.KsSymbolName
import kotlinx.cinterop.CFunction
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.CPointer
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.StableRef
import kotlinx.cinterop.asStableRef

// KSWIFTK: a `private const val` reference isn't evaluated when rendering the
// @Deprecated diagnostic message (it prints the identifier, not its value), so
// the message is inlined at each use instead of factored into a shared const
// the way upstream's DEPRECATED_API_MESSAGE does.

@Deprecated("This API is deprecated without replacement", level = DeprecationLevel.WARNING)
public fun COpaquePointer.callContinuation0() {
    val single = this.asStableRef<() -> Unit>()
    single.get()()
}

@Deprecated("This API is deprecated without replacement", level = DeprecationLevel.WARNING)
public fun <T1> COpaquePointer.callContinuation1() {
    val pair = this.asStableRef<Pair<StableRef<(T1) -> Unit>, T1>>().get()
    pair.first.get()(pair.second)
}

@Deprecated("This API is deprecated without replacement", level = DeprecationLevel.WARNING)
public fun <T1, T2> COpaquePointer.callContinuation2() {
    val (block, p1, p2) = this.asStableRef<Triple<StableRef<(T1, T2) -> Unit>, T1, T2>>().get()
    block.get()(p1, p2)
}

@KsSymbolName("kk_function_invoke")
private external fun invokeCallback(
    invoker: CPointer<CFunction<(COpaquePointer?) -> Unit>>,
    argument: COpaquePointer?
): Unit

@Deprecated("This API is deprecated without replacement", level = DeprecationLevel.WARNING)
@OptIn(ExperimentalNativeApi::class)
public class Continuation0(
    block: () -> Unit,
    private val invoker: CPointer<CFunction<(COpaquePointer?) -> Unit>>,
    private val singleShot: Boolean = false
) : Function0<Unit> {
    private val stable = StableRef.create(block)

    public override operator fun invoke() {
        invokeCallback(invoker, stable.asCPointer())
        if (singleShot) {
            stable.dispose()
        }
    }

    public fun dispose() {
        assert(!singleShot)
        stable.dispose()
    }
}

@Deprecated("This API is deprecated without replacement", level = DeprecationLevel.WARNING)
@OptIn(ExperimentalNativeApi::class)
public class Continuation1<T1>(
    block: (p1: T1) -> Unit,
    private val invoker: CPointer<CFunction<(COpaquePointer?) -> Unit>>,
    private val singleShot: Boolean = false
) : Function1<T1, Unit> {
    private val stable = StableRef.create(block)

    public override operator fun invoke(p1: T1) {
        val args = StableRef.create(Pair(stable, p1))
        try {
            invokeCallback(invoker, args.asCPointer())
        } finally {
            args.dispose()
        }
        if (singleShot) {
            stable.dispose()
        }
    }

    public fun dispose() {
        assert(!singleShot)
        stable.dispose()
    }
}

@Deprecated("This API is deprecated without replacement", level = DeprecationLevel.WARNING)
@OptIn(ExperimentalNativeApi::class)
public class Continuation2<T1, T2>(
    block: (p1: T1, p2: T2) -> Unit,
    private val invoker: CPointer<CFunction<(COpaquePointer?) -> Unit>>,
    private val singleShot: Boolean = false
) : Function2<T1, T2, Unit> {
    private val stable = StableRef.create(block)

    public override operator fun invoke(p1: T1, p2: T2) {
        val args = StableRef.create(Triple(stable, p1, p2))
        try {
            invokeCallback(invoker, args.asCPointer())
        } finally {
            args.dispose()
        }
        if (singleShot) {
            stable.dispose()
        }
    }

    public fun dispose() {
        assert(!singleShot)
        stable.dispose()
    }
}
