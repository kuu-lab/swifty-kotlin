@file:OptIn(ExperimentalForeignApi::class, ObsoleteWorkersApi::class)

package kotlin.native.concurrent

import kotlin.internal.KsSymbolName
import kotlin.native.internal.__nativeConcurrentActiveWorkers
import kotlin.native.internal.__nativeConcurrentCurrentWorker
import kotlin.native.internal.__nativeConcurrentStartWorker
import kotlin.native.internal.__nativeConcurrentTerminateWorker
import kotlin.native.internal.__nativeConcurrentWorkerFromCPointer
import kotlinx.cinterop.COpaquePointer
import kotlinx.cinterop.ExperimentalForeignApi

// The private payload is a runtime handle, not the public Worker.id.
@Suppress("NON_PUBLIC_PRIMARY_CONSTRUCTOR_OF_INLINE_CLASS")
@ObsoleteWorkersApi
public value class Worker @PublishedApi internal constructor(private val runtimeHandle: Int) {
    // KSwiftK compatibility property: the runtime exposes whether this
    // handle has terminated. Keep this a member for Worker-only imports.
    public val isTerminated: Boolean
        get() = this.__kkWorkerIsTerminated() != 0

    public val id: Int
        get() = this.__kkWorkerId()

    public val name: String
        get() = this.__kkWorkerName() ?: "worker $id"

    public fun executeAfter(afterMicroseconds: Long = 0L, operation: () -> Unit): Unit {
        if (afterMicroseconds < 0L) {
            throw IllegalArgumentException("Timeout parameter must be non-negative")
        }
        this.__kkWorkerExecuteAfter(afterMicroseconds, operation)
    }

    @IgnorableReturnValue
    public fun processQueue(): Boolean = this.__kkWorkerProcessQueue() != 0

    @IgnorableReturnValue
    public fun park(timeoutMicroseconds: Long, process: Boolean = false): Boolean {
        if (timeoutMicroseconds < -1L) {
            throw IllegalArgumentException()
        }
        return this.__kkWorkerPark(timeoutMicroseconds, process) != 0
    }

    @ExperimentalStdlibApi
    public val platformThreadId: ULong
        get() = this.__kkWorkerPlatformThreadId()

    @Deprecated("Use kotlinx.cinterop.StableRef instead", level = DeprecationLevel.WARNING)
    public fun asCPointer(): COpaquePointer? = this.__kkWorkerAsCPointer()

    @KsSymbolName("kk_worker_execute")
    public external fun <T1, T2> execute(
        mode: TransferMode,
        producer: () -> T1,
        job: (T1) -> T2
    ): Future<T2>

    public fun requestTermination(processScheduledJobs: Boolean = true): Future<Unit> =
        this.__kkWorkerRequestTermination(processScheduledJobs)

    public companion object {
        public fun start(errorReporting: Boolean = true, name: String? = null): Worker =
            __nativeConcurrentStartWorker(errorReporting, name)

        public val current: Worker
            get() = __nativeConcurrentCurrentWorker()

        @Deprecated("Use kotlinx.cinterop.StableRef instead", level = DeprecationLevel.WARNING)
        public fun fromCPointer(pointer: COpaquePointer?): Worker =
            workerFromOpaquePointer(pointer)

        @ExperimentalStdlibApi
        public val activeWorkers: List<Worker>
            get() = __nativeConcurrentActiveWorkers()
    }
}

@KsSymbolName("kk_worker_is_terminated")
private external fun Worker.__kkWorkerIsTerminated(): Int

@KsSymbolName("kk_worker_id")
private external fun Worker.__kkWorkerId(): Int

@KsSymbolName("kk_worker_name")
private external fun Worker.__kkWorkerName(): String?

@KsSymbolName("kk_worker_request_termination")
private external fun Worker.__kkWorkerRequestTermination(processScheduledJobs: Boolean): Future<Unit>

@KsSymbolName("kk_worker_execute_after")
private external fun Worker.__kkWorkerExecuteAfter(
    afterMicroseconds: Long,
    operation: () -> Unit
): Int

@KsSymbolName("kk_worker_process_queue")
private external fun Worker.__kkWorkerProcessQueue(): Int

@KsSymbolName("kk_worker_park")
private external fun Worker.__kkWorkerPark(timeoutMicroseconds: Long, process: Boolean): Int

@KsSymbolName("kk_worker_platform_thread_id")
private external fun Worker.__kkWorkerPlatformThreadId(): ULong

@KsSymbolName("kk_worker_as_cpointer")
private external fun Worker.__kkWorkerAsCPointer(): COpaquePointer?

public fun Worker.equals(other: Any?): Boolean =
    other is Worker && id == (other as Worker).id

public fun Worker.hashCode(): Int = id

public fun Worker.toString(): String = "Worker $name"

@ObsoleteWorkersApi
public inline fun <R> withWorker(
    name: String? = null,
    errorReporting: Boolean = true,
    block: Worker.() -> R
): R {
    val worker = __nativeConcurrentStartWorker(errorReporting, name)
    try {
        return worker.block()
    } finally {
        __nativeConcurrentTerminateWorker(worker)
    }
}

private fun workerFromOpaquePointer(pointer: COpaquePointer?): Worker =
    if (pointer != null) __nativeConcurrentWorkerFromCPointer(pointer) else throw IllegalArgumentException()
