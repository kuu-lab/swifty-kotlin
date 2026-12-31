/*
 * Copyright 2016-2024 JetBrains s.r.o. and respective authors and developers.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlinx-coroutines-test/common/src/TestBuilders.kt.
 */
package kotlinx.coroutines.test

import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.internal.KsSymbolName
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.ExperimentalCoroutinesApi

public typealias TestResult = Unit

@ExperimentalCoroutinesApi
public fun runTest(
    context: CoroutineContext = EmptyCoroutineContext,
    timeout: Duration = 60.seconds,
    testBody: suspend TestScope.() -> Unit
): TestResult {
    @KsSymbolName("kk_test_run_blocking")
    external fun runTestImpl(
        context: CoroutineContext,
        timeout: Duration,
        testBody: suspend TestScope.() -> Unit
    ): TestResult

    return runTestImpl(context, timeout, testBody)
}
