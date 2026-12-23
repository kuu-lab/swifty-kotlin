/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/jvm/src/kotlin/io/Closeable.kt.
 */

package kotlin.io

import kotlin.AutoCloseable
import kotlin.closeFinally
import kotlin.internal.KsSymbolName

public interface Closeable : AutoCloseable {
    public override fun close()
}

@KsSymbolName("__kk_closeable_create")
public external fun Closeable(closeAction: () -> Unit): Closeable

public inline fun <T : Closeable?, R> T.use(block: (T) -> R): R {
    val resource = this
    val closeable: AutoCloseable? = resource
    var primary: Throwable? = null
    try {
        return block(resource)
    } catch (failure: Throwable) {
        primary = failure
        throw failure
    } finally {
        closeable.closeFinally(primary)
    }
}
