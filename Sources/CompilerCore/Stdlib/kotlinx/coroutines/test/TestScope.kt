/*
 * Copyright 2016-2024 JetBrains s.r.o. and respective authors and developers.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlinx-coroutines-test/common/src/TestScope.kt.
 */
package kotlinx.coroutines.test

import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.internal.KsSymbolName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi

// KSP-1583: TestScope is an opaque runtime-handle type whose values are
// RuntimeCoroutineScope handles (HeaderHelpers+SyntheticCoroutineRegistry).
// That is what makes `launch {}`/`cancel()`/`isActive` inside a `runTest`
// body safe: the synthetic `kk_coroutine_scope_*` members fatal-error on
// anything that is not a real scope, so a Kotlin-object TestScope would
// crash on the first builder call.
//
// The declared scheduler property reads the opaque handle directly.
// The upstream currentTime extension below owns its real package declaration
// and forwards the same clock ABI.
// Extension properties also use the bound implicit receiver, including
// when it is captured by a nested lambda.
// `backgroundScope` is degraded to an alias of the
// test scope itself (`__kk_identity` returns the same handle) until scopes
// grow a separately cancellable child list.

public sealed interface TestScope : CoroutineScope {
    @KsSymbolName("kk_test_scope_scheduler")
    public val testScheduler: TestCoroutineScheduler
}

@KsSymbolName("kk_test_scope_new_with_context")
private external fun kkTestScopeNewWithContext(context: CoroutineContext): TestScope

@ExperimentalCoroutinesApi
public fun TestScope(context: CoroutineContext = EmptyCoroutineContext): TestScope =
    kkTestScopeNewWithContext(context)

@KsSymbolName("kk_test_scope_current_time")
private external fun readTestScopeCurrentTime(scope: TestScope): Long

@ExperimentalCoroutinesApi
public val TestScope.currentTime: Long
    get() = readTestScopeCurrentTime(this)

@ExperimentalCoroutinesApi
public fun TestScope.advanceTimeBy(delayTimeMillis: Long) {
    testScheduler.advanceTimeBy(delayTimeMillis)
    testScheduler.runCurrent()
}

@ExperimentalCoroutinesApi
public fun TestScope.advanceUntilIdle() = testScheduler.advanceUntilIdle()

@ExperimentalCoroutinesApi
public fun TestScope.runCurrent() = testScheduler.runCurrent()
