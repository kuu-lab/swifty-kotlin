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
