/*
 * Copyright 2016-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlinx.coroutines <kotlinx-coroutines-core/common/src/flow/operators/Share.kt>.
 */

package kotlinx.coroutines.flow

import kotlin.coroutines.CoroutineContext
import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.launch

internal interface SubscriptionAwareFlow<T> {
    suspend fun collectSubscribed(collector: suspend (T) -> Unit, onSubscribed: suspend () -> Unit)
}

@Suppress("UNCHECKED_CAST")
private suspend fun <T> Flow<T>.collectAfterSubscribing(
    collector: suspend (T) -> Unit,
    onSubscribed: suspend () -> Unit
) {
    if (this is SubscriptionAwareFlow<*>) {
        (this as SubscriptionAwareFlow<T>).collectSubscribed(collector, onSubscribed)
    } else {
        onSubscribed()
        collect(collector)
    }
}

private class ReadonlySharedFlow<T>(private val source: SharedFlow<T>) : SharedFlow<T>, SubscriptionAwareFlow<T> {
    override val replayCache: List<T>
        get() = source.replayCache

    override suspend fun collect(collector: suspend (T) -> Unit) {
        source.collect(collector)
    }

    override suspend fun collectSubscribed(collector: suspend (T) -> Unit, onSubscribed: suspend () -> Unit) {
        source.collectAfterSubscribing(collector, onSubscribed)
    }
}

private class ReadonlyStateFlow<T>(private val source: StateFlow<T>) : StateFlow<T>, SubscriptionAwareFlow<T> {
    override val value: T
        get() = source.value

    override val replayCache: List<T>
        get() = source.replayCache

    override suspend fun collect(collector: suspend (T) -> Unit) {
        source.collect(collector)
    }

    override suspend fun collectSubscribed(collector: suspend (T) -> Unit, onSubscribed: suspend () -> Unit) {
        source.collectAfterSubscribing(collector, onSubscribed)
    }
}

public fun <T> MutableSharedFlow<T>.asSharedFlow(): SharedFlow<T> = ReadonlySharedFlow(this)

public fun <T> MutableStateFlow<T>.asStateFlow(): StateFlow<T> = ReadonlyStateFlow(this)

public fun <T> SharedFlow<T>.buffer(
    capacity: Int = -2,
    onBufferOverflow: BufferOverflow = BufferOverflow.SUSPEND
): SharedFlow<T> {
    require(capacity >= 0 || capacity == -2 || capacity == -1) { "Invalid buffer capacity" }
    require(capacity != -1 || onBufferOverflow == BufferOverflow.SUSPEND) {
        "CONFLATED capacity cannot be used with non-default onBufferOverflow"
    }
    return this
}

public fun <T> SharedFlow<T>.flowOn(context: CoroutineContext): SharedFlow<T> = this

public fun <T> SharedFlow<T>.cancellable(): SharedFlow<T> = this

public fun <T> SharedFlow<T>.conflate(): SharedFlow<T> = this

public fun <T> StateFlow<T>.distinctUntilChanged(): StateFlow<T> = this

public fun <T> Flow<T>.shareIn(
    scope: CoroutineScope,
    started: SharingStarted,
    replay: Int = 0
): SharedFlow<T> {
    val shared = newSharedFlowForSharing<T>(replay)
    val sharing = launchSharing(scope, started, shared) {
        shared.resetReplayCache()
    }
    return SharingSharedFlow<T>(shared, sharing)
}

public fun <T> Flow<T>.stateIn(
    scope: CoroutineScope,
    started: SharingStarted,
    initialValue: T
): StateFlow<T> {
    val state = MutableStateFlow<T>(initialValue)
    val sharing = launchSharing(scope, started, state) {
        state.tryEmit(initialValue)
    }
    return SharingStateFlow<T>(state, sharing)
}

private fun <T> Flow<T>.launchSharing(
    scope: CoroutineScope,
    started: SharingStarted,
    collector: FlowCollector<T>,
    reset: () -> Unit
): SnapshotSharingController {
    val source = this
    val dispatcher = scope.coroutineContext[CoroutineDispatcher] ?: Dispatchers.Default
    val controller = SnapshotSharingController(scope, started, { source.collect(collector) }, reset)
    scope.launch(dispatcher, start = CoroutineStart.DEFAULT) {
        controller.collectCommands()
    }
    return controller
}

internal class SnapshotSharingController(
    private val scope: CoroutineScope,
    private val started: SharingStarted,
    private val collectUpstream: suspend () -> Unit,
    private val reset: () -> Unit
) {
    private val subscriptions = MutableStateFlow(0)
    private val lock = SynchronizedObject()
    private var upstreamJob: Job? = null
    // Upstream launches delayed strategies UNDISPATCHED, so a collector that
    // subscribes and unsubscribes before the sharing coroutine's first turn is
    // still observed. This controller coroutine is scheduled instead, so a
    // completed transient subscription is replayed through `sawSubscriber`.
    private var sawSubscriber = false

    suspend fun collectCommands() {
        when {
            // Built-in strategies collect upstream directly inside the sharing
            // coroutine, matching upstream's launchSharing: a finite upstream
            // then lets the coroutine complete, so an enclosing runBlocking or
            // coroutineScope can return. Parking it here instead would keep the
            // scope child alive forever and deadlock the owner.
            started.isEagerly() -> collectUpstream()
            started.isLazily() -> {
                subscriptions.first { count -> count > 0 || sawAnySubscriber() }
                collectUpstream()
            }
            else -> started.command(subscriptions).distinctUntilChanged().collect { command ->
                when (command) {
                    SharingCommand.START -> startUpstream()
                    SharingCommand.STOP -> stopUpstream()
                    SharingCommand.STOP_AND_RESET_REPLAY_CACHE -> {
                        stopUpstream()
                        reset()
                    }
                }
            }
        }
    }

    private fun sawAnySubscriber(): Boolean = synchronized(lock) { sawSubscriber }

    fun subscribe() {
        synchronized(lock) { sawSubscriber = true }
        subscriptions.update { it + 1 }
    }

    fun unsubscribe() {
        subscriptions.update { it - 1 }
    }

    private fun startUpstream() {
        synchronized(lock) {
            if (upstreamJob?.isActive == true) return
        }
        val upstreamAction = collectUpstream
        val job = scope.launch(start = CoroutineStart.LAZY) {
            upstreamAction()
        }
        synchronized(lock) {
            if (upstreamJob?.isActive == true) {
                job.cancel()
                return
            }
            upstreamJob = job
        }
        job.start()
    }

    private suspend fun stopUpstream() {
        val current = synchronized(lock) {
            val current = upstreamJob
            upstreamJob = null
            current
        }
        if (current != null) current.cancelAndJoin()
    }
}

private class SharingSharedFlow<T>(
    private val shared: SharedFlowImpl<T>,
    private val sharing: SnapshotSharingController
) : SharedFlow<T>, SubscriptionAwareFlow<T> {
    override val replayCache: List<T>
        get() = shared.replayCache

    override suspend fun collect(collector: suspend (T) -> Unit) {
        shared.collectImpl(collector, sharing, {})
    }

    override suspend fun collectSubscribed(collector: suspend (T) -> Unit, onSubscribed: suspend () -> Unit) {
        shared.collectImpl(collector, sharing, onSubscribed)
    }
}

private class SharingStateFlow<T>(
    private val state: MutableStateFlow<T>,
    private val sharing: SnapshotSharingController
) : StateFlow<T>, SubscriptionAwareFlow<T> {
    override val value: T
        get() = state.value

    override val replayCache: List<T>
        get() = state.replayCache

    override suspend fun collect(collector: suspend (T) -> Unit) {
        state.collectImpl(collector, sharing, {})
    }

    override suspend fun collectSubscribed(collector: suspend (T) -> Unit, onSubscribed: suspend () -> Unit) {
        state.collectImpl(collector, sharing, onSubscribed)
    }
}

public fun <T> SharedFlow<T>.onSubscription(action: suspend FlowCollector<T>.() -> Unit): SharedFlow<T> =
    SubscribedSharedFlow(this, action)

private class SubscribedSharedFlow<T>(
    private val source: SharedFlow<T>,
    private val action: suspend FlowCollector<T>.() -> Unit
) : SharedFlow<T>, SubscriptionAwareFlow<T> {
    override val replayCache: List<T>
        get() = source.replayCache

    override suspend fun collect(collector: suspend (T) -> Unit) {
        collectSubscribed(collector, {})
    }

    override suspend fun collectSubscribed(collector: suspend (T) -> Unit, onSubscribed: suspend () -> Unit) {
        source.collectAfterSubscribing(collector, {
            action(SendingCollector(collector))
            onSubscribed()
        })
    }
}
