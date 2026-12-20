private let atomicABI = RuntimeABISectionBuilder("Atomic")

public extension RuntimeABISpec {
    static let atomicFunctions: [RuntimeABIFunctionSpec] = [
        atomicABI.nt("kk_atomic_int_create", "initial"),
        atomicABI.nt("__kk_atomic_int_load", "receiver"),
        atomicABI.nt("__kk_atomic_int_store", "receiver value"),
        atomicABI.nt("__kk_atomic_int_exchange", "receiver new"),
        atomicABI.nt("kk_atomic_int_compareAndSet", "receiver expect update"),
        atomicABI.nt("__kk_atomic_int_compareAndExchange", "receiver expect update"),

        atomicABI.nt("__kk_atomic_int_fetchAndAdd", "receiver delta"),
        atomicABI.nt("__kk_atomic_int_addAndFetch", "receiver delta"),
        atomicABI.nt("__kk_atomic_int_fetchAndIncrement", "receiver"),
        atomicABI.nt("__kk_atomic_int_fetchAndDecrement", "receiver"),
        atomicABI.nt("__kk_atomic_int_incrementAndFetch", "receiver"),
        atomicABI.nt("__kk_atomic_int_decrementAndFetch", "receiver"),
        atomicABI.nt("kk_atomic_long_create", "initial"),
        atomicABI.nt("__kk_atomic_long_load", "receiver"),
        atomicABI.nt("__kk_atomic_long_store", "receiver value"),
        atomicABI.nt("__kk_atomic_long_exchange", "receiver new"),
        atomicABI.nt("kk_atomic_long_compareAndSet", "receiver expect update"),
        atomicABI.nt("__kk_atomic_long_compareAndExchange", "receiver expect update"),

        atomicABI.nt("__kk_atomic_long_fetchAndAdd", "receiver delta"),
        atomicABI.nt("__kk_atomic_long_addAndFetch", "receiver delta"),
        atomicABI.nt("__kk_atomic_long_fetchAndIncrement", "receiver"),
        atomicABI.nt("__kk_atomic_long_fetchAndDecrement", "receiver"),
        atomicABI.nt("__kk_atomic_long_incrementAndFetch", "receiver"),
        atomicABI.nt("__kk_atomic_long_decrementAndFetch", "receiver"),
        atomicABI.th("kk_atomic_int_array_create", "size"),
        atomicABI.th("kk_atomic_int_array_size", "receiver"),
        atomicABI.nt("__kk_atomic_int_array_load", "receiver index"),
        atomicABI.nt("__kk_atomic_int_array_store", "receiver index value"),
        atomicABI.nt("__kk_atomic_int_array_exchange", "receiver index newValue"),
        atomicABI.nt("__kk_atomic_int_array_compareAndExchange", "receiver index expect update"),

        atomicABI.nt("__kk_atomic_int_array_fetchAndAdd", "receiver index delta"),
        atomicABI.nt("__kk_atomic_int_array_addAndFetch", "receiver index delta"),
        atomicABI.th("kk_atomic_long_array_create", "size"),
        atomicABI.th("kk_atomic_long_array_size", "receiver"),
        atomicABI.nt("__kk_atomic_long_array_load", "receiver index"),
        atomicABI.nt("__kk_atomic_long_array_store", "receiver index value"),
        atomicABI.nt("__kk_atomic_long_array_exchange", "receiver index newValue"),
        atomicABI.nt("__kk_atomic_long_array_compareAndExchange", "receiver index expect update"),

        atomicABI.nt("__kk_atomic_long_array_fetchAndAdd", "receiver index delta"),
        atomicABI.nt("__kk_atomic_long_array_addAndFetch", "receiver index delta"),
        atomicABI.nt("kk_atomic_ref_array_exchangeAt", "receiver index newValue"),

        atomicABI.nt("kk_atomic_bool_create", "initial"),
        atomicABI.nt("__kk_atomic_bool_load", "receiver"),
        atomicABI.nt("__kk_atomic_bool_store", "receiver value"),
        atomicABI.nt("__kk_atomic_bool_exchange", "receiver new"),
        atomicABI.nt("__kk_atomic_bool_compareAndExchange", "receiver expect update"),

        atomicABI.nt("kk_atomic_ref_array_of", "elements"),
        atomicABI.nt("kk_atomic_ref_create", "initial"),
        atomicABI.nt("__kk_atomic_ref_load", "receiver"),
        atomicABI.nt("__kk_atomic_ref_store", "receiver value"),
        atomicABI.nt("__kk_atomic_ref_exchange", "receiver new"),
        atomicABI.nt("__kk_atomic_ref_compareAndExchange", "receiver expect update"),

        atomicABI.th("kk_atomic_ref_array_compareAndSetAt", "receiver index expect update"),
    ]
}

private let atomicfuABI = RuntimeABISectionBuilder("AtomicfuSynchronization")

public extension RuntimeABISpec {
    static let atomicfuSynchronizationFunctions: [RuntimeABIFunctionSpec] = [
        atomicfuABI.nt("__kk_atomicfu_lock_new", "ownerErrorKind"),
        atomicfuABI.th("__kk_atomicfu_lock_lock", "kernel outThrown"),
        atomicfuABI.th("__kk_atomicfu_lock_try_lock", "kernel timeoutNanos outThrown", raw: true),
        atomicfuABI.th("__kk_atomicfu_lock_unlock", "kernel outThrown"),
        atomicfuABI.nt("__kk_atomicfu_parker_new"),
        atomicfuABI.th("__kk_atomicfu_parker_wait", "kernel timeoutNanos outThrown"),
        atomicfuABI.th("__kk_atomicfu_parker_unpark", "kernel outThrown"),
        atomicfuABI.th("__kk_atomicfu_current_parking_handle", "fnPtr closureRaw outThrown"),
    ]
}

private let coroutineABI = RuntimeABISectionBuilder("Coroutine")

public extension RuntimeABISpec {
    static let coroutineSuspendedSpec: RuntimeABIFunctionSpec = coroutineABI.nt("kk_coroutine_suspended", ret: .opaquePointer)
    static let createCoroutineUninterceptedSpec: RuntimeABIFunctionSpec = coroutineABI.nt("kk_create_coroutine_unintercepted", "entryPointRaw completionContinuation")
    static let startCoroutineUninterceptedOrReturnSpec: RuntimeABIFunctionSpec = coroutineABI.th("kk_start_coroutine_unintercepted_or_return", "entryPointRaw continuation outThrown")
    static let testScopeCurrentTimeSpec: RuntimeABIFunctionSpec = coroutineABI.nt("kk_test_scope_current_time", "scopeHandle")
    static let testSchedulerCurrentTimeSpec: RuntimeABIFunctionSpec = coroutineABI.nt("kk_test_scheduler_current_time", "schedulerHandle")
    static let testSchedulerAdvanceTimeBySpec: RuntimeABIFunctionSpec = coroutineABI.nt("kk_test_scheduler_advance_time_by", "schedulerHandle delayTimeMillis")
    static let bridgeMutexCreateSpec: RuntimeABIFunctionSpec = coroutineABI.th("__kk_mutex_create")
    static let mutexLockSpec: RuntimeABIFunctionSpec = coroutineABI.th("kk_mutex_lock", "handle continuation")
    static let mutexUnlockSpec: RuntimeABIFunctionSpec = coroutineABI.th("kk_mutex_unlock", "handle outThrown")
    static let bridgeMutexTryLockSpec: RuntimeABIFunctionSpec = coroutineABI.th("__kk_mutex_tryLock", "handle")
    static let bridgeMutexIsLockedSpec: RuntimeABIFunctionSpec = coroutineABI.th("__kk_mutex_isLocked", "handle")
    static let bridgeMutexHoldsLockSpec: RuntimeABIFunctionSpec = coroutineABI.th("__kk_mutex_holdsLock", "handle owner")
    static let bridgeLockWithLockSpec: RuntimeABIFunctionSpec = coroutineABI.th("__kk_lock_withLock", "handle actionFnPtr closureRaw outThrown")
    static let semaphoreReleaseSpec: RuntimeABIFunctionSpec = coroutineABI.th("kk_semaphore_release", "handle outThrown")

    static let coroutineFunctions: [RuntimeABIFunctionSpec] = [
        coroutineSuspendedSpec,
        coroutineABI.nt("kk_coroutine_continuation_new", "functionID"),
        coroutineABI.nt("kk_coroutine_current_context"),
        coroutineABI.nt("kk_coroutine_call_direct_suspend", "entryPointRaw childContinuation callerContinuationRaw"),
        coroutineABI.th("kk_suspend_coroutine_orreturn", "blockRaw continuation outThrown"),
        coroutineABI.nt("kk_coroutine_child_share_interception", "childContinuation callerContinuationRaw", ret: .void),
        coroutineABI.th("kk_coroutine_call_suspend_wrapper", "entryPointRaw continuation outThrown"),
        coroutineABI.nt("kk_coroutine_continuation_factory", "contextRaw resumeWithRaw"),
        createCoroutineUninterceptedSpec,
        startCoroutineUninterceptedOrReturnSpec,
        coroutineABI.nt("kk_create_coroutine_unintercepted_no_receiver", "functionRaw functionContextRaw completionContinuation"),
        coroutineABI.th("kk_start_coroutine_unintercepted_or_return_no_receiver", "functionRaw functionContextRaw completionContinuation outThrown"),
        coroutineABI.nt("kk_create_coroutine_unintercepted_with_receiver", "functionRaw functionContextRaw receiverRaw completionContinuation"),
        coroutineABI.th("kk_start_coroutine_unintercepted_or_return_with_receiver", "functionRaw functionContextRaw receiverRaw completionContinuation outThrown"),
        coroutineABI.nt("kk_coroutine_state_enter", "continuation functionID"),
        coroutineABI.nt("kk_coroutine_state_set_label", "continuation label"),
        coroutineABI.nt("kk_coroutine_state_exit", "continuation value"),
        coroutineABI.nt("kk_coroutine_state_set_spill", "continuation slot value"),
        coroutineABI.nt("kk_coroutine_state_get_spill", "continuation slot"),
        coroutineABI.nt("kk_coroutine_state_set_completion", "continuation value"),
        coroutineABI.nt("kk_coroutine_state_get_completion", "continuation"),
        coroutineABI.nt("kk_coroutine_state_get_thrown_exception", "continuation"),
        coroutineABI.th("__kk_run_blocking_context", "context fnOrBox env outThrown"),
        coroutineABI.th("kk_kxmini_run_blocking", "entryPointRaw functionID outThrown"),
        coroutineABI.nt("kk_kxmini_launch", "entryPointRaw functionID"),
        coroutineABI.nt("kk_kxmini_async", "entryPointRaw functionID"),
        coroutineABI.nt("kk_kxmini_async_await", "handle continuation"),
        coroutineABI.nt("kk_kxmini_delay", "milliseconds continuation"),
        coroutineABI.nt("kk_coroutine_yield", "continuation"),
        coroutineABI.nt("kk_coroutine_launcher_arg_set", "continuation index:int64 value:int64", ret: .int64),
        coroutineABI.nt("kk_coroutine_launcher_arg_get", "continuation index:int64", ret: .int64),
        coroutineABI.th("kk_kxmini_run_blocking_with_cont", "entryPointRaw continuation outThrown"),
        coroutineABI.nt("kk_kxmini_launch_with_cont", "entryPointRaw continuation"),
        coroutineABI.nt("kk_kxmini_async_with_cont", "entryPointRaw continuation"),
        coroutineABI.th("kk_produce", "entryPointRaw capture0"),
        coroutineABI.th("kk_kxmini_produce_with_cont", "entryPointRaw continuation"),
        coroutineABI.nt("kk_kxmini_launch_with_dispatcher", "entryPointRaw functionID dispatcherRaw"),
        coroutineABI.nt("kk_kxmini_launch_with_dispatcher_and_cont", "entryPointRaw continuation dispatcherRaw"),
        coroutineABI.nt("kk_kxmini_launch_lazy", "entryPointRaw functionID"),
        coroutineABI.nt("kk_kxmini_launch_lazy_with_cont", "entryPointRaw continuation"),
        coroutineABI.nt("kk_kxmini_launch_undispatched", "entryPointRaw functionID"),
        coroutineABI.nt("kk_kxmini_launch_undispatched_with_cont", "entryPointRaw continuation"),
        // CoroutineStart.ATOMIC / LAZY / UNDISPATCHED async (STDLIB-CORO-001).
        // The launch family above returns a Job handle; these return a Deferred
        // one carrying the block's result, so each start mode needs its own
        // entry point rather than sharing launch's.
        coroutineABI.nt("kk_kxmini_async_atomic", "entryPointRaw functionID"),
        coroutineABI.nt("kk_kxmini_async_atomic_with_cont", "entryPointRaw continuation"),
        coroutineABI.nt("kk_kxmini_async_lazy", "entryPointRaw functionID"),
        coroutineABI.nt("kk_kxmini_async_lazy_with_cont", "entryPointRaw continuation"),
        coroutineABI.nt("kk_kxmini_async_undispatched", "entryPointRaw functionID"),
        coroutineABI.nt("kk_kxmini_async_undispatched_with_cont", "entryPointRaw continuation"),
        coroutineABI.nt("kk_flow_create", "emitterFnPtr continuation"),
        coroutineABI.nt("kk_channel_flow_create", "emitterFnPtr continuation"),
        coroutineABI.nt("kk_callback_flow_create", "emitterFnPtr continuation"),
        coroutineABI.th("kk_flow_emit", "flowHandle value tag outThrown"),
        coroutineABI.th("kk_flow_collect", "flowHandle collectorFnPtr collectorEnvPtr continuation outThrown"),
        coroutineABI.th("__kk_flow_collectLatest", "flowHandle collectorFnPtr collectorEnvPtr continuation outThrown"),
        coroutineABI.nt("__kk_flow_retain", "flowHandle"),
        coroutineABI.nt("__kk_flow_release", "flowHandle"),
        coroutineABI.nt("__kk_flow_to_list", "flowHandle continuation"),
        coroutineABI.nt("__kk_flow_first", "flowHandle continuation"),
        coroutineABI.th("__kk_flow_single", "flowHandle continuation outThrown"),
        coroutineABI.th("__kk_flow_zip", "lhsHandle rhsHandle transformFnPtr continuation"),
        coroutineABI.th("__kk_flow_combine", "lhsHandle rhsHandle transformFnPtr continuation"),
        coroutineABI.th("__kk_flow_merge", "lhsHandle rhsHandle continuation"),
        coroutineABI.th("__kk_flow_flat_map_concat", "flowHandle transformFnPtr continuation"),
        coroutineABI.th("__kk_flow_flat_map_merge", "flowHandle transformFnPtr continuation"),
        coroutineABI.th("__kk_flow_flat_map_latest", "flowHandle transformFnPtr continuation"),
        // flatMapLatestRuntime forwards the suspend transform as a single boxed
        // function value (resolved through runtimeFunctionValueBox /
        // runtimeInvokeSuspendFunction) — no (fnPtr, env) pair is emitted, so
        // this bridge is (flowHandle, mapperFnPtr, outThrown).
        coroutineABI.th("__kk_flow_flat_map_latest_external", "flowHandle mapperFnPtr outThrown"),
        coroutineABI.th("kk_dispatcher_main"),
        coroutineABI.th("__kk_dispatcher_named", "kind"),
        coroutineABI.th("__kk_dispatcher_immediate", "dispatcher getterSlot outThrown"),
        coroutineABI.th("__kk_dispatcher_limited_parallelism", "dispatcher parallelism nameRaw"),
        coroutineABI.th("__kk_dispatcher_immediate_or_self", "dispatcher"),
        coroutineABI.th("__kk_dispatcher_is_unconfined", "dispatcher"),
        coroutineABI.th("__kk_dispatcher_is_dispatch_needed", "dispatcher"),
        coroutineABI.th("__kk_dispatcher_as_executor", "dispatcher outThrown"),
        coroutineABI.th("__kk_dispatcher_default_execute", "runnableRaw outThrown"),
        coroutineABI.th("__kk_coroutine_new_thread_pool_executor", "nThreads nameRaw scheduled outThrown"),
        coroutineABI.th("kk_with_context", "dispatcher blockFnPtr continuation outThrown"),
        coroutineABI.th("kk_coroutine_name_create", "nameRaw"),
        coroutineABI.th("kk_coroutine_name_get", "handleRaw"),
        coroutineABI.th("kk_coroutine_name_key"),
        coroutineABI.th("kk_coroutine_name_key_get", "receiver"),
        coroutineABI.nt("kk_continuation_interceptor_key"),
        coroutineABI.nt("kk_coroutine_dispatcher_key"),
        coroutineABI.nt("kk_exception_handler_key"),
        coroutineABI.th("kk_exception_handler_create", "handlerFnPtr"),
        coroutineABI.nt("kk_exception_handler_invoke", "handlerRaw contextRaw exceptionRaw"),
        coroutineABI.nt("kk_handle_coroutine_exception", "contextRaw exceptionRaw"),
        coroutineABI.nt("kk_context_plus", "leftRaw rightRaw"),
        coroutineABI.th("__kk_context_plus_dispatch", "contextRaw otherRaw outThrown"),
        coroutineABI.nt("kk_context_get", "contextRaw keyRaw"),
        coroutineABI.nt("__kk_is_native_dispatcher", "receiver"),
        coroutineABI.nt("__kk_job_is_runtime", "receiver"),
        coroutineABI.nt("__kk_dispatcher_default_method", "receiver virtualMethod defaultMethod"),
        coroutineABI.th("__kk_context_get_dispatch", "contextRaw keyRaw outThrown"),
        coroutineABI.th("kk_context_fold", "contextRaw initial operationFnPtr closureRaw outThrown"),
        coroutineABI.nt("kk_context_minusKey", "contextRaw keyRaw"),
        coroutineABI.th("__kk_context_minusKey_dispatch", "contextRaw keyRaw outThrown"),
        coroutineABI.th("kk_context_get_dispatcher", "contextRaw"),
        coroutineABI.th("__kk_continuation_intercepted", "continuationRaw interceptorKey outThrown"),
        coroutineABI.th("__kk_start_coroutine_cancellable", "functionRaw completionRaw outThrown", ret: .void),
        coroutineABI.th("kk_continuation_interceptor_intercept_continuation", "interceptorRaw continuationRaw"),
        coroutineABI.th("kk_with_context_full", "contextRaw blockFnPtr continuation outThrown"),
        coroutineABI.th("__kk_channel_await_close", "handle outThrown"),
        coroutineABI.th("kk_channel_create", "capacity"),
        coroutineABI.th("kk_channel_send", "handle value continuation outThrown"),
        coroutineABI.nt("__kk_select_try_receive", "handle"),
        coroutineABI.nt("__kk_select_builder_exchange", "builder"),
        coroutineABI.nt("__kk_select_start_job", "job"),
        coroutineABI.nt("__kk_select_builder_current"),
        coroutineABI.nt("__kk_select_state_new"),
        coroutineABI.nt("__kk_select_clause_new", "state"),
        coroutineABI.nt("__kk_select_try_select", "clause"),
        coroutineABI.nt("__kk_select_try_select_result", "clause result"),
        coroutineABI.nt("__kk_select_mark_selected", "state"),
        coroutineABI.nt("__kk_select_selected_clause", "state"),
        coroutineABI.nt("__kk_select_state_finish", "state"),
        coroutineABI.nt("__kk_select_poll_receive", "handle clause"),
        coroutineABI.nt("__kk_select_poll_send", "handle clause value"),
        coroutineABI.nt("__kk_select_poll_lock", "handle clause owner"),
        coroutineABI.th("kk_channel_receive", "handle continuation outValue:nullableIntptrPointer outThrown"),
        coroutineABI.nt("kk_channel_close", "handle"),
        coroutineABI.th("kk_channel_is_closed_token", "status"),
        coroutineABI.nt("__kk_channel_create_with_policy", "capacity onBufferOverflow"),
        coroutineABI.nt("__kk_channel_invoke_on_close", "handle handlerFnPtr handlerClosureRaw"),
        coroutineABI.nt("__kk_channel_try_receive", "handle"),
        coroutineABI.nt("__kk_channel_try_send", "handle value"),
        coroutineABI.nt("__kk_channel_receive_catching", "handle continuation"),
        coroutineABI.nt("__kk_channel_send_blocking", "handle value"),
        coroutineABI.nt("__kk_channel_result_status", "boxRaw"),
        coroutineABI.nt("__kk_channel_result_value_or_null", "boxRaw"),
        coroutineABI.th("__kk_channel_result_get_or_throw", "boxRaw outThrown"),
        coroutineABI.nt("__kk_identity", "value"),
        coroutineABI.nt("__kk_produce_launch", "channelHandle entryPointRaw closureRaw"),
        coroutineABI.nt("__kk_produce_launch_with_cont", "channelHandle entryPointRaw continuation"),
        coroutineABI.nt("__kk_actor_scope_mark", "channelHandle"),
        coroutineABI.nt("kk_coroutine_scope_async", "scope context start entryPointRaw closureRaw"),
        coroutineABI.nt("kk_coroutine_scope_async_with_cont", "scope context start entryPointRaw continuation scopeSlot"),
        coroutineABI.nt("__kk_coroutine_scope_launch_context", "scope context start entryPointRaw closureRaw"),
        coroutineABI.nt("__kk_coroutine_scope_launch_context_with_cont", "scope context start entryPointRaw continuation scopeSlot"),
        coroutineABI.nt("kk_coroutine_scope_new"),
        coroutineABI.nt("kk_coroutine_scope_new_detached"),
        coroutineABI.nt("kk_coroutine_scope_cancel", "scopeHandle"),
        coroutineABI.nt("kk_coroutine_scope_fail", "scopeHandle exception"),
        coroutineABI.nt("kk_coroutine_scope_wait", "scopeHandle"),
        coroutineABI.nt("kk_coroutine_scope_new_with_context", "contextRaw"),
        coroutineABI.nt("kk_test_scope_new_with_context", "contextRaw"),
        // KSP-1583: kotlinx.coroutines.test — runTest mints a TestScope over
        // the context and invokes the test body with `this` bound to it.
        // The suspend block value crosses as the (entryPointRaw, closureRaw)
        // pair function-typed parameters use at the ABI boundary; resolvable
        // suspend literals route to the _with_cont launcher variant instead
        // (scope in launcherArgs[0]). outThrown forwards a body-thrown
        // exception to the runTest caller.
        coroutineABI.th("kk_test_run_blocking", "contextRaw timeoutRaw entryPointRaw closureRaw outThrown"),
        coroutineABI.th("kk_test_run_blocking_with_cont", "contextRaw timeoutRaw entryPointRaw continuation scopeSlotRaw outThrown"),
        coroutineABI.nt("kk_test_scope_scheduler", "scopeHandle"),
        testScopeCurrentTimeSpec,
        coroutineABI.nt("kk_test_scheduler_new"),
        testSchedulerCurrentTimeSpec,
        testSchedulerAdvanceTimeBySpec,
        coroutineABI.nt("kk_test_scheduler_advance_until_idle", "schedulerHandle"),
        coroutineABI.nt("kk_test_scheduler_run_current", "schedulerHandle"),
        // `CoroutineScope.launch { }` (receiver-aware launcher): fire-and-forget like
        // kk_kxmini_launch, so no outThrown parameter -- it returns a Job immediately
        // rather than blocking for the body's result.
        coroutineABI.nt("kk_coroutine_scope_launch", "scopeHandle entryPointRaw functionID"),
        coroutineABI.nt("kk_coroutine_scope_launch_with_cont", "scopeHandle entryPointRaw continuation"),
        coroutineABI.nt("kk_job_new"),
        coroutineABI.nt("__kk_job_bind_wrapper", "wrapper job parent"),
        coroutineABI.th("__kk_deferred_get_completed", "handle outThrown"),
        coroutineABI.th("__kk_deferred_completion_exception", "handle outThrown"),
        coroutineABI.nt("kk_supervisor_job_new"),
        coroutineABI.nt("kk_non_cancellable_instance"),
        coroutineABI.nt("kk_context_is_active", "contextRaw"),
        coroutineABI.th("kk_ensure_active", "outThrown"),
        coroutineABI.nt("kk_job_start", "jobHandle", raw: true),
        coroutineABI.th("kk_job_join", "jobHandle continuation outThrown"),
        coroutineABI.nt("kk_await_cancellation", "continuation"),
        coroutineABI.th("kk_job_await_completion", "jobHandle continuation outThrown"),
        coroutineABI.nt("__kk_coroutine_scope_context", "handle"),
        coroutineABI.nt("__kk_coroutine_scope_is_runtime", "handle"),
        coroutineABI.th("kk_coroutine_scope_is_active", "scopeHandle"),
        coroutineABI.nt("kk_coroutine_current_is_active"),
        coroutineABI.nt("kk_coroutine_current_scope"),
        coroutineABI.th("kk_coroutine_check_cancellation", "continuation outThrown"),
        coroutineABI.nt("kk_is_cancellation_exception", "throwableRaw"),
        coroutineABI.nt("kk_job_cancel", "jobHandle"),
        coroutineABI.nt("kk_job_cancel_with_cause", "jobHandle cause"),
        coroutineABI.th("kk_context_cancel", "contextRaw causeRaw"),
        coroutineABI.th("kk_context_cancel_no_cause", "contextRaw"),
        coroutineABI.nt("kk_job_complete", "jobHandle value"),
        coroutineABI.nt("kk_job_complete_unit", "jobHandle"),
        coroutineABI.nt("kk_job_complete_exceptionally", "jobHandle exception"),
        coroutineABI.nt("kk_job_is_active", "jobHandle"),
        coroutineABI.nt("kk_job_is_completed", "jobHandle"),
        coroutineABI.nt("kk_job_is_cancelled", "jobHandle"),
        coroutineABI.nt("kk_job_get_cancellation_exception", "jobHandle"),
        coroutineABI.nt("__kk_job_invoke_on_completion", "jobHandle onCancelling invokeImmediately handlerFnPtr handlerClosureRaw"),
        coroutineABI.nt("__kk_job_children", "jobHandle"),
        coroutineABI.nt("__kk_job_parent", "jobHandle"),
        coroutineABI.nt("kk_job_key"),
        coroutineABI.nt("kk_job_key_get", "receiver"),
        coroutineABI.nt("__kk_job_attach_to_parent", "jobHandle parentHandle"),
        coroutineABI.th("kk_job_get_child_cancellation_cause", "jobHandle outThrown"),
        coroutineABI.th("kk_job_parent_cancelled", "jobHandle parentHandle outThrown"),
        coroutineABI.nt("kk_job_child_cancelled", "jobHandle cause"),
        coroutineABI.nt("kk_job_attach_child", "jobHandle childHandle"),
        coroutineABI.nt("kk_child_handle_parent", "handleRaw"),
        coroutineABI.nt("kk_child_handle_dispose", "handleRaw"),
        coroutineABI.nt("kk_child_handle_child_cancelled", "handleRaw cause"),
        coroutineABI.nt("__kk_job_dispose_handle", "jobHandle handlerID", ret: .void),
        coroutineABI.nt("kk_context_get_job", "contextRaw"),
        coroutineABI.th("kk_coroutine_cancel_current", "message causeRaw"),
        bridgeMutexCreateSpec,

        mutexLockSpec,
        mutexUnlockSpec,
        coroutineABI.th("__kk_mutex_lock_owner", "handle owner continuation outThrown"),
        coroutineABI.th("__kk_mutex_unlock_owner", "handle owner outThrown"),
        bridgeMutexTryLockSpec,
        coroutineABI.th("__kk_mutex_tryLock_owner", "handle owner outThrown"),
        bridgeMutexIsLockedSpec,
        bridgeMutexHoldsLockSpec,
        bridgeLockWithLockSpec,
        coroutineABI.th("__kk_semaphore_create", "permits"),
        coroutineABI.th("kk_semaphore_acquire", "handle continuation"),
        semaphoreReleaseSpec,
        coroutineABI.th("__kk_semaphore_tryAcquire", "handle"),
        coroutineABI.th("__kk_semaphore_availablePermits", "handle"),
    ]
}

private let coroutineProbesABI = RuntimeABISectionBuilder("Coroutine")

public extension RuntimeABISpec {
    static let coroutineDebugProbesFunctions: [RuntimeABIFunctionSpec] = [
        coroutineProbesABI.nt("kk_debug_probes_get_creation_stack_traces"),
        coroutineProbesABI.nt("kk_debug_probes_get_sanitize_stack_traces"),
        coroutineProbesABI.nt("kk_debug_probes_install"),
        coroutineProbesABI.nt("kk_debug_probes_is_installed"),
        coroutineProbesABI.nt("kk_debug_probes_set_creation_stack_traces", "enabled"),
        coroutineProbesABI.nt("kk_debug_probes_set_sanitize_stack_traces", "enabled"),
        coroutineProbesABI.nt("kk_debug_probes_snapshot_context", "snapshotHandle index"),
        coroutineProbesABI.nt("kk_debug_probes_snapshot_count", "snapshotHandle"),
        coroutineProbesABI.nt("kk_debug_probes_snapshot_create"),
        coroutineProbesABI.nt("kk_debug_probes_snapshot_creation_trace_at", "snapshotHandle index frameIndex"),
        coroutineProbesABI.nt("kk_debug_probes_snapshot_creation_trace_count", "snapshotHandle index"),
        coroutineProbesABI.nt("kk_debug_probes_snapshot_release", "snapshotHandle"),
        coroutineProbesABI.nt("kk_debug_probes_snapshot_state", "snapshotHandle index"),
        coroutineProbesABI.nt("kk_debug_probes_uninstall"),
    ]
}

private let deepRecursiveABI = RuntimeABISectionBuilder("DeepRecursive")

public extension RuntimeABISpec {
    static let deepRecursiveFunctions: [RuntimeABIFunctionSpec] = [
        deepRecursiveABI.nt("__kk_deep_recursive_function_new", "fnPtr functionID closureRaw launcherArgCount"),
        deepRecursiveABI.th("__kk_deep_recursive_function_invoke", "functionRaw value outThrown"),
        deepRecursiveABI.nt("__kk_deep_recursive_scope_callRecursive", "scopeRaw value continuation"),
        deepRecursiveABI.nt("__kk_deep_recursive_function_callRecursive", "functionRaw value continuation"),
    ]
}

private let exceptionABI = RuntimeABISectionBuilder("Exception")

public extension RuntimeABISpec {
    static let bridgeThrowableNewSpec: RuntimeABIFunctionSpec = exceptionABI.th("__kk_throwable_new", "message:nullableOpaquePointer", ret: .opaquePointer)
    static let bridgeThrowableNewCauseSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_throwable_new_cause", "causeRaw", ret: .opaquePointer)
    static let bridgeThrowableSetOptionsSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_throwable_set_options", "throwableRaw suppressionEnabledRaw writableStackTraceRaw")
    static let bridgeNoWhenBranchMatchedExceptionNewSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_no_when_branch_matched_exception_new")
    static let bridgeNoWhenBranchMatchedExceptionNewMessageSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_no_when_branch_matched_exception_new_message", "messageRaw")
    static let bridgeNoWhenBranchMatchedExceptionNewMessageCauseSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_no_when_branch_matched_exception_new_message_cause", "messageRaw causeRaw")
    static let bridgeNoWhenBranchMatchedExceptionNewCauseSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_no_when_branch_matched_exception_new_cause", "causeRaw")
    static let bridgeConcurrentModificationExceptionNewSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_concurrent_modification_exception_new")
    static let bridgeConcurrentModificationExceptionNewMessageSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_concurrent_modification_exception_new_message", "messageRaw")
    static let bridgeConcurrentModificationExceptionNewMessageCauseSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_concurrent_modification_exception_new_message_cause", "messageRaw causeRaw")
    static let bridgeConcurrentModificationExceptionNewCauseSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_concurrent_modification_exception_new_cause", "causeRaw")
    static let bridgeArrayIndexOutOfBoundsExceptionNewSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_array_index_out_of_bounds_exception_new")
    static let bridgeArrayIndexOutOfBoundsExceptionNewMessageSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_array_index_out_of_bounds_exception_new_message", "messageRaw")
    static let throwableIsCancellationSpec: RuntimeABIFunctionSpec = exceptionABI.nt("kk_throwable_is_cancellation", "throwableRaw")
    static let bridgeSynchronizedSpec: RuntimeABIFunctionSpec = exceptionABI.th("__kk_synchronized", "lock fnPtr closureRaw outThrown")
    static let bridgeThrowableRawStackFramesSpec: RuntimeABIFunctionSpec = exceptionABI.th("__kk_throwable_rawStackFrames", "throwableRaw outThrown")
    static let bridgeThrowableStackTraceSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_throwable_stackTrace", "throwableRaw")
    static let bridgeThrowableSetStackTraceSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_throwable_setStackTrace", "throwableRaw stackTraceRaw")
    static let bridgeThrowableToStringSpec: RuntimeABIFunctionSpec = exceptionABI.th("__kk_throwable_toString", "throwableRaw outThrown")
    static let bridgePrintStderrSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_printStderr", "messageRaw")
    static let bridgeThrowableSuppressedRawSpec: RuntimeABIFunctionSpec = exceptionABI.nt("__kk_throwable_suppressedRaw", "throwableRaw")
    static let runtimeStackTraceEnterSpec: RuntimeABIFunctionSpec = exceptionABI.nt(
        "kk_runtime_stack_trace_enter", "classNameRaw methodNameRaw fileNameRaw line"
    )
    static let runtimeStackTraceSetLocationSpec: RuntimeABIFunctionSpec = exceptionABI.nt(
        "kk_runtime_stack_trace_set_location", "fileNameRaw line"
    )
    static let runtimeStackTraceExitSpec: RuntimeABIFunctionSpec = exceptionABI.nt("kk_runtime_stack_trace_exit")

    static let exceptionFunctions: [RuntimeABIFunctionSpec] = [
        bridgeThrowableNewSpec,
        exceptionABI.nt("__kk_throwable_new_with_cause", "message:nullableOpaquePointer causeRaw", ret: .opaquePointer),
        bridgeThrowableNewCauseSpec,
        bridgeThrowableSetOptionsSpec,
        exceptionABI.nt("__kk_freezing_exception_new", "toFreezeRaw blockerRaw"),
        bridgeNoWhenBranchMatchedExceptionNewSpec,
        bridgeNoWhenBranchMatchedExceptionNewMessageSpec,
        bridgeNoWhenBranchMatchedExceptionNewMessageCauseSpec,
        bridgeNoWhenBranchMatchedExceptionNewCauseSpec,
        bridgeConcurrentModificationExceptionNewSpec,
        bridgeConcurrentModificationExceptionNewMessageSpec,
        exceptionABI.nt("__kk_invalid_mutability_exception_new_message", "messageRaw"),
        bridgeConcurrentModificationExceptionNewMessageCauseSpec,
        bridgeConcurrentModificationExceptionNewCauseSpec,
        bridgeArrayIndexOutOfBoundsExceptionNewSpec,
        bridgeArrayIndexOutOfBoundsExceptionNewMessageSpec,
        exceptionABI.nt("__kk_array_store_exception_new"),
        exceptionABI.nt("__kk_array_store_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_string_index_out_of_bounds_exception_new"),
        exceptionABI.nt("__kk_string_index_out_of_bounds_exception_new_message", "messageRaw"),
        // Per-type explicit constructor entry points (catch-clause sibling-type
        // discrimination fix). Each built-in exception class below gets its own
        // direct `__kk_*` constructor bridge instead of sharing
        // the type-erased __kk_throwable_new/__kk_throwable_new_with_cause, so the
        // allocated RuntimeThrowableBox subclass carries the correct runtime type
        // identity for kk_op_is / catch-clause dispatch.
        exceptionABI.nt("__kk_exception_new"),
        exceptionABI.nt("__kk_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_exception_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_character_coding_exception_new"),
        exceptionABI.nt("__kk_character_coding_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_kotlin_nothing_value_exception_new"),
        exceptionABI.nt("__kk_kotlin_nothing_value_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_kotlin_nothing_value_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_kotlin_nothing_value_exception_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_error_new"),
        exceptionABI.nt("__kk_error_new_message", "messageRaw"),
        exceptionABI.nt("__kk_error_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_error_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_exception_in_initializer_error_new"),
        exceptionABI.nt("__kk_exception_in_initializer_error_new_message", "messageRaw"),
        exceptionABI.nt("__kk_exception_in_initializer_error_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_kotlin_reflection_not_supported_error_new"),
        exceptionABI.nt("__kk_kotlin_reflection_not_supported_error_new_message", "messageRaw"),
        exceptionABI.nt("__kk_kotlin_reflection_not_supported_error_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_kotlin_reflection_not_supported_error_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_not_implemented_error_new"),
        exceptionABI.nt("__kk_not_implemented_error_new_message", "messageRaw"),
        exceptionABI.nt("__kk_out_of_memory_error_new"),
        exceptionABI.nt("__kk_out_of_memory_error_new_message", "messageRaw"),
        exceptionABI.nt("__kk_stack_overflow_error_new"),
        exceptionABI.nt("__kk_stack_overflow_error_new_message", "messageRaw"),
        exceptionABI.nt("__kk_stack_overflow_error_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_stack_overflow_error_new_cause", "causeRaw"),
        // Per-frame stack guard invoked by generated function prologues:
        // returns 0 while the caller's stack marker sits above the current
        // thread's overflow bound, or a StackOverflowError handle once it
        // drops below it (KUU-1384).
        exceptionABI.nt("kk_stack_overflow_check", "marker"),
        exceptionABI.nt("__kk_assertion_error_new"),
        exceptionABI.nt("__kk_assertion_error_new_message", "messageRaw"),
        exceptionABI.nt("__kk_assertion_error_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_illegal_state_exception_new"),
        exceptionABI.nt("__kk_null_pointer_exception_new"),
        exceptionABI.nt("__kk_illegal_state_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_illegal_state_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_illegal_state_exception_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_cancellation_exception_new"),
        exceptionABI.nt("__kk_cancellation_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_cancellation_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_cancellation_exception_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_closed_receive_channel_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_closed_send_channel_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_illegal_argument_exception_new"),
        exceptionABI.nt("__kk_illegal_argument_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_illegal_argument_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_illegal_argument_exception_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_invalid_parameter_exception_new"),
        exceptionABI.nt("__kk_invalid_parameter_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_invalid_parameter_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_invalid_parameter_exception_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_unsupported_operation_exception_new"),
        exceptionABI.nt("__kk_unsupported_operation_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_unsupported_operation_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_unsupported_operation_exception_new_cause", "causeRaw"),
        exceptionABI.nt("__kk_no_such_element_exception_new"),
        exceptionABI.nt("__kk_no_such_element_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_arithmetic_exception_new"),
        exceptionABI.nt("__kk_arithmetic_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_class_cast_exception_new"),
        exceptionABI.nt("__kk_class_cast_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_type_cast_exception_new"),
        exceptionABI.nt("__kk_type_cast_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_uninitialized_property_access_exception_new"),
        exceptionABI.nt("__kk_uninitialized_property_access_exception_new_message", "messageRaw"),
        exceptionABI.nt("__kk_uninitialized_property_access_exception_new_message_cause", "messageRaw causeRaw"),
        exceptionABI.nt("__kk_uninitialized_property_access_exception_new_cause", "causeRaw"),
        exceptionABI.th("kk_negative_array_size_exception_new"),
        exceptionABI.th("kk_negative_array_size_exception_new_message", "messageRaw"),
        throwableIsCancellationSpec,
        exceptionABI.nt("kk_abort_unreachable", "outThrown"),
        bridgeSynchronizedSpec,
        exceptionABI.th("__kk_assertions_enabled"),
        exceptionABI.th("kk_assertions_set_enabled", "enabled"),
        exceptionABI.th("kk_dispatch_error"),
        exceptionABI.nt("__kk_throwable_message", "throwableRaw"),
        exceptionABI.nt("__kk_throwable_setMessage", "throwableRaw messageRaw"),
        exceptionABI.nt("__kk_throwable_cause", "throwableRaw"),
        bridgeThrowableRawStackFramesSpec,
        bridgeThrowableStackTraceSpec,
        bridgeThrowableSetStackTraceSpec,
        bridgeThrowableToStringSpec,
        bridgePrintStderrSpec,
        runtimeStackTraceEnterSpec,
        runtimeStackTraceSetLocationSpec,
        runtimeStackTraceExitSpec,
        exceptionABI.nt("__kk_throwable_setCause", "throwableRaw causeRaw"),
        exceptionABI.th("__kk_throwable_initCause", "throwableRaw causeRaw outThrown"),
        exceptionABI.nt("__kk_throwable_adoptCause", "throwableRaw sourceRaw"),
        exceptionABI.nt("__kk_throwable_appendSuppressed", "throwableRaw suppressedRaw"),
        bridgeThrowableSuppressedRawSpec,
        exceptionABI.nt("__kk_throwable_captureStackTrace", "throwableRaw"),
    ]
}

private let fileSystemExceptionABI = RuntimeABISectionBuilder("FileSystemException")

public extension RuntimeABISpec {
    static let fileSystemExceptionFunctions: [RuntimeABIFunctionSpec] = [
        fileSystemExceptionABI.nt("__kk_file_system_exception_new_file", "fileRaw"),
        fileSystemExceptionABI.nt("__kk_file_system_exception_new_file_other", "fileRaw otherRaw"),
        fileSystemExceptionABI.nt("__kk_file_system_exception_new_file_other_reason", "fileRaw otherRaw reasonRaw"),
        fileSystemExceptionABI.nt("__kk_file_already_exists_exception_new_file", "fileRaw"),
        fileSystemExceptionABI.nt("__kk_file_already_exists_exception_new_file_other", "fileRaw otherRaw"),
        fileSystemExceptionABI.nt("__kk_file_already_exists_exception_new_file_other_reason", "fileRaw otherRaw reasonRaw"),
        fileSystemExceptionABI.nt("__kk_access_denied_exception_new_file", "fileRaw"),
        fileSystemExceptionABI.nt("__kk_access_denied_exception_new_file_other", "fileRaw otherRaw"),
        fileSystemExceptionABI.nt("__kk_access_denied_exception_new_file_other_reason", "fileRaw otherRaw reasonRaw"),
        fileSystemExceptionABI.nt("__kk_no_such_file_exception_new_file", "fileRaw"),
        fileSystemExceptionABI.nt("__kk_no_such_file_exception_new_file_other", "fileRaw otherRaw"),
        fileSystemExceptionABI.nt("__kk_no_such_file_exception_new_file_other_reason", "fileRaw otherRaw reasonRaw"),
        fileSystemExceptionABI.nt("__kk_file_system_exception_file", "selfRaw"),
        fileSystemExceptionABI.nt("__kk_file_system_exception_other", "selfRaw"),
        fileSystemExceptionABI.nt("__kk_file_system_exception_reason", "selfRaw"),
    ]
}

private let gcABI = RuntimeABISectionBuilder("GC")

public extension RuntimeABISpec {
    static let gcFunctions: [RuntimeABIFunctionSpec] = [
        gcABI.nt("kk_gc_store_global", "slot:nullableIntptrPointer value", ret: .intptr),
        gcABI.nt("kk_gc_store_thread_local_global", "slot:nullableIntptrPointer value", ret: .intptr),
        gcABI.nt("kk_gc_shadow_push", ret: .intptr),
        gcABI.nt("kk_gc_shadow_set", "slot value", ret: .intptr),
        gcABI.nt("kk_gc_shadow_pop", "result thrown", ret: .intptr),
        gcABI.nt("__kk_gc_mutator_enter", ret: .void),
        gcABI.nt("__kk_gc_mutator_leave", ret: .void),
        gcABI.nt("__kk_gc_safepoint", ret: .void),
        gcABI.nt("__kk_gc_mutator_blocking_begin", ret: .void),
        gcABI.nt("__kk_gc_mutator_blocking_end", ret: .void),
        gcABI.nt("kk_register_global_root", "slot:nullableRawPointerPointer"),
        gcABI.nt("kk_gc_push_root_frame", "rootSlots:nullableOpaquePointer rootCount"),
        gcABI.nt("kk_gc_frame_leave", "returnValue hasRootFrame"),
        gcABI.nt("kk_gc_frame_enter", "rootSlots:nullableOpaquePointer rootCount", ret: .intptr),
        gcABI.nt(
            "kk_gc_frame_enter_traced",
            "rootSlots:nullableOpaquePointer rootCount classNameRaw methodNameRaw fileNameRaw line",
            ret: .intptr
        ),
        gcABI.nt("kk_gc_frame_exit", "result thrown", ret: .intptr),
        gcABI.th("kk_register_coroutine_root", "value:nullableOpaquePointer", ret: .void),
        gcABI.th("kk_unregister_coroutine_root", "value:nullableOpaquePointer", ret: .void),
    ]
}

private let nativeConcurrentABI = RuntimeABISectionBuilder("NativeConcurrent")

public extension RuntimeABISpec {
    static let nativeConcurrentFunctions: [RuntimeABIFunctionSpec] = [
        nativeConcurrentABI.nt("__kk_native_concurrent_active_workers"),
        nativeConcurrentABI.nt("__kk_native_concurrent_attach_object_graph", "stableRaw"),
        nativeConcurrentABI.nt("__kk_native_concurrent_consume_future", "futureHandle"),
        nativeConcurrentABI.nt("__kk_native_concurrent_current_worker"),
        nativeConcurrentABI.nt("__kk_native_concurrent_detach_object_graph", "modeRaw valueRaw"),
        nativeConcurrentABI.nt("__kk_native_concurrent_execute_impl", "workerHandle modeRaw jobArgumentRaw jobPointerHandle"),
        nativeConcurrentABI.nt("__kk_native_concurrent_start_worker", "errorReportingRaw nameRaw"),
        nativeConcurrentABI.nt("__kk_native_concurrent_terminate_worker", "workerHandle"),
        nativeConcurrentABI.nt("__kk_native_concurrent_wait_for_multiple_futures", "futuresHandle timeoutMillis"),
        nativeConcurrentABI.nt("__kk_native_concurrent_wait_worker_termination", "workerHandle"),
        nativeConcurrentABI.nt("__kk_native_concurrent_worker_from_cpointer", "pointerHandle"),
    ]
}

private let nativeRefABI = RuntimeABISectionBuilder("NativeRef")

public extension RuntimeABISpec {
    static let nativeRefFunctions: [RuntimeABIFunctionSpec] = [
        nativeRefABI.nt("kk_weak_ref_create", "objectRaw"),
        nativeRefABI.nt("kk_weak_ref_get", "weakRefRaw"),
        nativeRefABI.nt("kk_weak_ref_get_rooted", "weakRefRaw slot"),
        nativeRefABI.nt("kk_weak_ref_clear", "weakRefRaw"),
        nativeRefABI.nt("kk_cleaner_create", "valueRaw blockRaw"),
        nativeRefABI.nt("kk_gc_schedule", "gcRaw"),
        nativeRefABI.nt("kk_gc_last_gc_info", "gcRaw"),
        nativeRefABI.nt("kk_gc_target_heap_bytes", "gcRaw"),
        nativeRefABI.nt("kk_gc_target_heap_bytes_set", "gcRaw value"),
        nativeRefABI.nt("kk_gc_target_heap_utilization", "gcRaw"),
        nativeRefABI.nt("kk_gc_target_heap_utilization_set", "gcRaw value"),
        nativeRefABI.nt("kk_gc_max_heap_bytes", "gcRaw"),
        nativeRefABI.nt("kk_gc_max_heap_bytes_set", "gcRaw value"),
        nativeRefABI.nt("kk_gc_main_thread_finalizer_processor_available", "receiverRaw"),
        nativeRefABI.nt("kk_gc_main_thread_finalizer_processor_batch_size_load", "receiverRaw"),
        nativeRefABI.nt("kk_gc_main_thread_finalizer_processor_batch_size_store", "receiverRaw value"),
        nativeRefABI.nt("kk_gc_main_thread_finalizer_processor_max_time_in_task_load", "receiverRaw"),
        nativeRefABI.nt("kk_gc_main_thread_finalizer_processor_max_time_in_task_store", "receiverRaw value"),
        nativeRefABI.nt("kk_gc_main_thread_finalizer_processor_min_time_between_tasks_load", "receiverRaw"),
        nativeRefABI.nt("kk_gc_main_thread_finalizer_processor_min_time_between_tasks_store", "receiverRaw value"),
        nativeRefABI.nt("__kk_debugging_is_thread_state_runnable"),
        nativeRefABI.nt("__kk_debugging_force_checked_shutdown_get"),
        nativeRefABI.nt("__kk_debugging_force_checked_shutdown_set", "value"),
        nativeRefABI.nt("__kk_debugging_dump_memory", "fd"),
    ]
}

public extension RuntimeABISpec {
    static let compilerInternalNonThrowingCalleeNames: Set<String> = [
        "__kk_int_range_induction_add",
        "__kk_int_range_induction_le",
        "kk_for_lowered",
        "kk_int_narrow",
        "kk_lambda_invoke",
        "kk_op_add",
        "kk_op_dmul",
        "kk_op_ishl",
        "kk_op_ishr",
        "kk_op_iushr",
        "kk_op_lshl",
        "kk_op_lshr",
        "kk_op_lushr",
        "kk_op_mul",
        "kk_op_sub",
        "kk_op_uge",
        "kk_op_ugt",
        "kk_op_ule",
        "kk_op_ult",
        "kk_op_uminus",
        "kk_op_uplus",
        "kk_uint_narrow",
    ]

    static let compilerInternalBuiltinCalleeNames: Set<String> = [
        "__kk_string_struct_get_length",
        "kk_string_struct_get_length",
        "length",
    ]

    static let compilerGeneratedLinkNamePrefix = "kk_fn_"

    static var nonThrowingRuntimeCalleeNames: Set<String> {
        let fromSpec = Set(allFunctions.lazy.filter { !$0.isThrowing }.map(\.name))
        return fromSpec.union(compilerInternalNonThrowingCalleeNames)
    }
}

private let resultABI = RuntimeABISectionBuilder("Result")

public extension RuntimeABISpec {
    static let resultFunctions: [RuntimeABIFunctionSpec] = [
        resultABI.nt("kk_runtime_result_success", "value"),
        resultABI.nt("kk_runtime_result_is_success", "resultRaw"),
        resultABI.nt("kk_runtime_result_is_failure", "resultRaw"),
        resultABI.nt("kk_runtime_result_value_or_null", "resultRaw"),
        resultABI.th("kk_runtime_result_get_or_throw", "resultRaw outThrown"),
        resultABI.nt("kk_runtime_result_exception_or_null", "resultRaw"),
        resultABI.th("kk_runtime_result_run_catching", "fnPtr closureRaw outThrown"),
        resultABI.th("kk_runtime_result_get_or_else", "resultRaw fnPtr closureRaw outThrown"),
        resultABI.th("kk_runtime_result_map", "resultRaw fnPtr closureRaw outThrown"),
        resultABI.th("kk_runtime_result_fold", "resultRaw successFnPtr successClosureRaw failureFnPtr failureClosureRaw outThrown"),
        resultABI.th("kk_runtime_result_on_success", "resultRaw fnPtr closureRaw outThrown"),
        resultABI.th("kk_runtime_result_on_failure", "resultRaw fnPtr closureRaw outThrown"),
        resultABI.th("kk_runtime_result_recover", "resultRaw fnPtr closureRaw outThrown"),
        resultABI.th("kk_runtime_result_recover_catching", "resultRaw fnPtr closureRaw outThrown"),
    ]
}

private let threadLocalABI = RuntimeABISectionBuilder("ThreadLocal")

public extension RuntimeABISpec {
    static let threadLocalNewBridgeSpec = threadLocalABI.nt("__kk_thread_local_new")

    static let threadLocalHasValueBridgeSpec = threadLocalABI.nt("__kk_thread_local_has_value", "receiver")

    static let threadLocalValueBridgeSpec = threadLocalABI.nt("__kk_thread_local_value", "receiver")

    static let threadLocalStoreBridgeSpec = threadLocalABI.nt("__kk_thread_local_store", "receiver value")

    static let threadLocalFunctions: [RuntimeABIFunctionSpec] = [
        threadLocalNewBridgeSpec,
        threadLocalHasValueBridgeSpec,
        threadLocalValueBridgeSpec,
        threadLocalStoreBridgeSpec,
        threadLocalABI.nt("__kk_thread_local_remove", "receiver"),
        threadLocalABI.nt("__kk_thread_non_daemon_start"),
        threadLocalABI.nt("__kk_thread_non_daemon_finish"),
        threadLocalABI.nt("__kk_thread_wait_non_daemon"),
        threadLocalABI.nt("__kk_thread_report_uncaught", "exception"),
    ]
}
