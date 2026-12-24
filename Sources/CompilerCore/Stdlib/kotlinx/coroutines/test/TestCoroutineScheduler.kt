/*
 * Copyright 2016-2024 JetBrains s.r.o. and respective authors and developers.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlinx-coroutines-test/common/src/TestCoroutineScheduler.kt.
 */
package kotlinx.coroutines.test

import kotlin.internal.KsSymbolName
import kotlinx.coroutines.ExperimentalCoroutinesApi

// KSP-1583: the scheduler is an opaque runtime handle. The clock and task
// queue remain in RuntimeTestScheduler; the Kotlin declaration owns only
// the existing public constructor and has no Kotlin object storage.
public class TestCoroutineScheduler @KsSymbolName("kk_test_scheduler_new") constructor()

@KsSymbolName("kk_test_scheduler_current_time")
private external fun kkTestSchedulerCurrentTime(scheduler: TestCoroutineScheduler): Long

@KsSymbolName("kk_test_scheduler_advance_time_by")
private external fun kkTestSchedulerAdvanceTimeBy(scheduler: TestCoroutineScheduler, delayTimeMillis: Long)

@KsSymbolName("kk_test_scheduler_advance_until_idle")
private external fun kkTestSchedulerAdvanceUntilIdle(scheduler: TestCoroutineScheduler)

@KsSymbolName("kk_test_scheduler_run_current")
private external fun kkTestSchedulerRunCurrent(scheduler: TestCoroutineScheduler)

@ExperimentalCoroutinesApi
public val TestCoroutineScheduler.currentTime: Long
    get() = kkTestSchedulerCurrentTime(this)

@ExperimentalCoroutinesApi
public fun TestCoroutineScheduler.advanceTimeBy(delayTimeMillis: Long) {
    if (delayTimeMillis < 0) {
        throw IllegalArgumentException("advanceTimeBy called with a negative delayTimeMillis: $delayTimeMillis")
    }
    kkTestSchedulerAdvanceTimeBy(this, delayTimeMillis)
}

@ExperimentalCoroutinesApi
public fun TestCoroutineScheduler.advanceUntilIdle() = kkTestSchedulerAdvanceUntilIdle(this)

@ExperimentalCoroutinesApi
public fun TestCoroutineScheduler.runCurrent() = kkTestSchedulerRunCurrent(this)
