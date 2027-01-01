import Dispatch
import Foundation
@testable import Runtime
import Testing

// The existing production tuning type can be exercised using scalar-only
// independent instances. No global runtime state or collector is touched.
@Suite
struct RuntimeGCTuningContextTests {
    @Test
    func independentTuningInstancesResetOnlyHeapValues() {
        let first = RuntimeGCTuningState()
        let second = RuntimeGCTuningState()
        let defaultTarget = second.currentTargetHeapBytes()
        let defaultUtilization = second.currentTargetHeapUtilization()
        let defaultMax = second.currentMaxHeapBytes()
        let defaultBatch = second.currentMainThreadFinalizerProcessorBatchSize()
        let defaultMaxTime = second.currentMainThreadFinalizerProcessorMaxTimeInTaskNs()
        let defaultMinTime = second.currentMainThreadFinalizerProcessorMinTimeBetweenTasksNs()

        first.setTargetHeapBytes(42)
        first.setTargetHeapUtilization(0.75)
        first.setMaxHeapBytes(99)
        first.setMainThreadFinalizerProcessorBatchSize(23)
        first.setMainThreadFinalizerProcessorMaxTimeInTaskNs(456)
        first.setMainThreadFinalizerProcessorMinTimeBetweenTasksNs(789)
        #expect(first.currentTargetHeapBytes() == 42)
        #expect(first.currentTargetHeapUtilization() == 0.75)
        #expect(first.currentMaxHeapBytes() == 99)
        #expect(second.currentTargetHeapBytes() == defaultTarget)
        #expect(second.currentTargetHeapUtilization() == defaultUtilization)
        #expect(second.currentMaxHeapBytes() == defaultMax)
        #expect(second.currentMainThreadFinalizerProcessorBatchSize() == defaultBatch)
        #expect(second.currentMainThreadFinalizerProcessorMaxTimeInTaskNs() == defaultMaxTime)
        #expect(second.currentMainThreadFinalizerProcessorMinTimeBetweenTasksNs() == defaultMinTime)

        first.reset()
        #expect(first.currentTargetHeapBytes() == defaultTarget)
        #expect(first.currentTargetHeapUtilization() == defaultUtilization)
        #expect(first.currentMaxHeapBytes() == max(defaultTarget, Int(clamping: ProcessInfo.processInfo.physicalMemory)))
        #expect(first.currentMainThreadFinalizerProcessorBatchSize() == 23)
        #expect(first.currentMainThreadFinalizerProcessorMaxTimeInTaskNs() == 456)
        #expect(first.currentMainThreadFinalizerProcessorMinTimeBetweenTasksNs() == 789)
    }

    @Test
    func concurrentAccessUsesEachInstancesOwnValues() {
        let first = RuntimeGCTuningState()
        let second = RuntimeGCTuningState()
        DispatchQueue.concurrentPerform(iterations: 32) { i in
            let context = i.isMultiple(of: 2) ? first : second
            let expected = i.isMultiple(of: 2) ? 42 : 84
            context.setTargetHeapBytes(expected)
            context.setMainThreadFinalizerProcessorBatchSize(expected * 2)
            #expect(context.currentTargetHeapBytes() == expected)
            #expect(context.currentMainThreadFinalizerProcessorBatchSize() == expected * 2)
        }
        #expect(first.currentTargetHeapBytes() == 42)
        #expect(second.currentTargetHeapBytes() == 84)
        #expect(first.currentMainThreadFinalizerProcessorBatchSize() == 84)
        #expect(second.currentMainThreadFinalizerProcessorBatchSize() == 168)
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeGCTuningFinalizerABITests {
    @Test
    func finalizerSettingsRoundTripAndRemainAcrossHeapReset() {
        let originalBatch = kk_gc_main_thread_finalizer_processor_batch_size_load(0)
        let originalMaxTime = kk_gc_main_thread_finalizer_processor_max_time_in_task_load(0)
        let originalMinTime = kk_gc_main_thread_finalizer_processor_min_time_between_tasks_load(0)
        defer {
            _ = kk_gc_main_thread_finalizer_processor_batch_size_store(0, originalBatch)
            _ = kk_gc_main_thread_finalizer_processor_max_time_in_task_store(0, originalMaxTime)
            _ = kk_gc_main_thread_finalizer_processor_min_time_between_tasks_store(0, originalMinTime)
        }
        #expect(kk_gc_main_thread_finalizer_processor_batch_size_store(0, 23) == 0)
        #expect(kk_gc_main_thread_finalizer_processor_max_time_in_task_store(0, 456) == 0)
        #expect(kk_gc_main_thread_finalizer_processor_min_time_between_tasks_store(0, 789) == 0)
        #expect(kk_gc_main_thread_finalizer_processor_batch_size_load(0) == 23)
        #expect(kk_gc_main_thread_finalizer_processor_max_time_in_task_load(0) == 456)
        #expect(kk_gc_main_thread_finalizer_processor_min_time_between_tasks_load(0) == 789)
        let resetCompleted = kk_runtime_reset_gc()
        #expect(resetCompleted)
        #expect(kk_gc_main_thread_finalizer_processor_batch_size_load(0) == 23)
        #expect(kk_gc_main_thread_finalizer_processor_max_time_in_task_load(0) == 456)
        #expect(kk_gc_main_thread_finalizer_processor_min_time_between_tasks_load(0) == 789)
    }
}

#if canImport(Testing)
@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeMemoryTests {
    @Test
    func testResidentPageBytesClampOverflowAndPreserveValidCounts() {
        let pageSize: Int64 = 4096
        let maximumWholePages = Int64.max / pageSize
        #expect(runtimeResidentPageBytes(0, pageSize: pageSize) == 0)
        #expect(runtimeResidentPageBytes(2, pageSize: pageSize) == 8192)
        #expect(runtimeResidentPageBytes(maximumWholePages, pageSize: pageSize) == maximumWholePages * pageSize)
        #expect(runtimeResidentPageBytes(maximumWholePages + 1, pageSize: pageSize) == Int64.max)
        #expect(runtimeResidentPageBytes(Int64.max, pageSize: Int64.max) == Int64.max)
        #expect(runtimeResidentPageBytes(Int64.max, pageSize: 1) == Int64.max)
        #expect(runtimeResidentPageBytes(7, pageSize: 0) == 7)
        #expect(runtimeResidentPageBytes(7, pageSize: -1) == 7)
        #expect(runtimeResidentPageBytes(-1, pageSize: pageSize) == 0)
        #expect(runtimeResidentPageBytes(Int64.min, pageSize: pageSize) == 0)
    }

    @Test
    func testMemoryMetricsStayWithinExpectedBounds() {
        let runtimeHandle = __kk_runtime_getRuntime()
        #expect(runtimeHandle != 0)

        let total = __kk_runtime_totalMemory()
        let free = __kk_runtime_freeMemory()
        let max = __kk_runtime_maxMemory()

        #expect(total > 0)
        #expect(free >= 0)
        #expect(max >= total)
    }

    @Test
    func testRuntimeAvailableProcessorsMatchesPlatformCount() {
        let processors = __kk_runtime_availableProcessors()
        #expect(processors >= 1)
        #expect(processors == kk_platform_getAvailableProcessors(0))
    }

    @Test
    func testSystemGCLeavesMetricsQueryable() {
        __kk_system_gc()

        #expect(__kk_runtime_totalMemory() > 0)
        #expect(__kk_runtime_maxMemory() >= __kk_runtime_totalMemory())
    }

    @Test
    func testAnyJavaClassReturnsNonNullObjectHandle() {
        let handle1 = __kk_any_javaClass(0)
        let handle2 = __kk_any_javaClass(42)

        #expect(handle1 != 0)
        #expect(handle2 != 0)
        #expect(handle1 != handle2)
    }
}
#endif

@testable import Runtime
import Testing

// STDLIB-NATIVE-REF-001: Inventory of kotlin.native.ref / kotlin.native.runtime APIs.
//
// This file documents what is implemented vs. what is missing in the KSwiftK
// runtime with respect to the Kotlin/Native standard library API surface.
//
// RUNTIME IMPLEMENTED (tested here and in RuntimeNativeRefRuntimeABITests):
//   kotlin.native.runtime namespace (via java.lang / System shims):
//     - System.gc()              -> __kk_system_gc()     (calls kk_gc_collect internally)
//     - Runtime.getRuntime()     -> __kk_runtime_getRuntime()
//     - Runtime.totalMemory()    -> __kk_runtime_totalMemory()
//     - Runtime.freeMemory()     -> __kk_runtime_freeMemory()
//     - Runtime.maxMemory()      -> __kk_runtime_maxMemory()
//
//   kotlin.native.ref shim (via kk_pin / kk_freeze):
//     - Pinned<T> (pin / unpin / get) -> kk_pin_object / kk_unpin_object / kk_pinned_get
//     - freeze() / isFrozen            -> runtimeFreezeObject / kk_is_frozen
//     - WeakReference<T>               -> kk_weak_ref_create / kk_weak_ref_get / kk_weak_ref_clear
//     - createCleaner(value, block)    -> kk_cleaner_create / kk_cleaner_clean / kk_cleaner_dispose
//
//   kotlin.native.runtime.GC:
//     - GC.collect()               -> kk_gc_collect()
//     - GC.schedule()              -> kk_gc_schedule()
//     - GC.lastGCInfo              -> kk_gc_last_gc_info() (KUU-2691: per-pass
//       RuntimeGCInfoSnapshot recorded under gcLock, surfaced as GCInfo)
//     - GC.targetHeapBytes         -> kk_gc_target_heap_bytes()
//     - GC.targetHeapUtilization   -> kk_gc_target_heap_utilization()
//     - GC.maxHeapBytes            -> kk_gc_max_heap_bytes()
//
//   kotlin.native.runtime.Debugging (source-backed, KSP-1260; see Stdlib/kotlin/native/runtime/Debugging.kt):
//     - Debugging.areAssertionsEnabled    -> __kk_assertions_enabled() (kk_assertions_* shim, unrelated to Debugging.kt)
//     - Debugging.setAssertionsEnabled()  -> kk_assertions_set_enabled()
//     - Debugging.isThreadStateRunnable   -> __kk_debugging_is_thread_state_runnable()
//     - Debugging.forceCheckedShutdown    -> __kk_debugging_force_checked_shutdown_get/_set()
//     - Debugging.dumpMemory(fd)          -> __kk_debugging_dump_memory()
//
//   Retained as raw Swift test instrumentation only (no longer exposed on the
//   Kotlin Debugging surface; kk_debugging_gc_suspend_count/kk_debugging_thread_count
//   are not part of the real kotlinc 2.3.10 API):
//     - kk_debugging_gc_suspend_count()
//     - kk_debugging_thread_count()
//     - kk_debugging_global_object_count()
//
// SEMA EXPOSED (compile-time stubs):
//   - kotlin.native.ref.WeakReference<T>
//   - kotlin.native.ref.WeakReference.get()
//   - kotlin.native.ref.WeakReference.clear()
//   - kotlin.native.ref.createCleaner(value, block)
//   - kotlin.native.runtime.GC (source-backed: see GC.kt)
//   - kotlin.native.runtime.GCInfo
//   - kotlin.native.runtime.GCInfo.* timing / summary properties
//   - kotlin.native.runtime.RootSetStatistics
//   - kotlin.native.runtime.RootSetStatistics.* root count properties
//   - kotlin.native.runtime.NativeRuntimeApi
//
// SOURCE-BACKED (Stdlib/kotlin/native/runtime/Debugging.kt, KSP-1260):
//   - kotlin.native.runtime.Debugging
//   - kotlin.native.runtime.Debugging.isThreadStateRunnable
//   - kotlin.native.runtime.Debugging.forceCheckedShutdown
//   - kotlin.native.runtime.Debugging.dumpMemory(fd)
//
// SOURCE-BACKED (Stdlib/kotlin/native/runtime/GCInfo.kt, KSP-1266/1267/1272):
//   - kotlin.native.runtime.MemoryUsage
//   - kotlin.native.runtime.MemoryUsage.totalObjectsSizeBytes
//   - kotlin.native.runtime.SweepStatistics
//   - kotlin.native.runtime.SweepStatistics.sweptCount / keptCount

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeNativeRefGCTests {
    // MARK: - GC.collect() (kk_gc_collect)

    @Test func gcCollectMultipleTimesIsIdempotent() {
        // Repeated collects must leave the heap in the same state each time.
        let before = kk_runtime_heap_object_count()
        for _ in 0 ..< 3 {
            kk_gc_collect()
        }
        #expect(
            kk_runtime_heap_object_count() == before,
            "heap object count should be unchanged after repeated collects on an empty heap"
        )
    }

    @Test func gcCollectOnEmptyHeapIsNoOp() {
        // When no heap objects exist, collect should succeed immediately.
        #expect(kk_runtime_heap_object_count() == 0)
        kk_gc_collect()
        #expect(kk_runtime_heap_object_count() == 0)
    }
}

// NOTE: RuntimeNativeRefMemoryTests, RuntimeNativeRefPinnedTests,
// RuntimeNativeRefFreezeTests, RuntimeNativeRefDebuggingTests are defined in
// RuntimeNativeRefRuntimeABITests.swift (merged from master, STDLIB-NATIVE-REF-003).
// Only the GC tests unique to STDLIB-NATIVE-REF-001 are kept here.
