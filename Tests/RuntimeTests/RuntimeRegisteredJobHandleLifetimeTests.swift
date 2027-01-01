@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeRegisteredJobHandleLifetimeTests {
    @Test func childHandleLookupRequiresRegistrationWhileOwnerLives() {
        let job = RuntimeJobHandle()
        let child = RuntimeChildHandleBox(parent: job, childHandle: 0)
        let raw = registerRuntimeObject(child)
        #expect(runtimeJobFamilyNominalTypeID(rawValue: raw) == runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.ChildHandle"))
        #expect(kk_child_handle_parent(raw) == job.sourceIdentityHandle)
        #expect(runtimeReleaseObject(raw))
        withExtendedLifetime(child) {
            #expect(runtimeJobFamilyNominalTypeID(rawValue: raw) == nil)
            #expect(kk_child_handle_parent(raw) == runtimeNullSentinelInt)
            #expect(kk_child_handle_dispose(raw) == 0)
        }
    }

    @Test func jobWrapperDebugStringRejectsUnregisteredRetainedWrapper() {
        let jobRaw = kk_job_new()
        defer { _ = runtimeReleaseObject(jobRaw) }
        let wrapper = RuntimeObjectBox(length: 0, classID: 123)
        let raw = registerRuntimeObject(wrapper)
        #expect(__kk_job_bind_wrapper(raw, jobRaw, 0) == jobRaw)
        #expect(runtimeJobWrapperDebugString(raw) != nil)
        #expect(runtimeReleaseObject(raw))
        withExtendedLifetime(wrapper) {
            #expect(runtimeJobWrapperDebugString(raw) == nil)
        }
    }

    @Test func cancellationRecognitionKeepsTypeDiscriminationAndMembership() throws {
        let nativeRaw = runtimeAllocateCancellationException(message: "cancelled")
        let native = try #require(resolveRuntimeHandle(nativeRaw, as: RuntimeCancellationBox.self))
        let source = RuntimeObjectBox(length: 0, classID: runtimeStableNominalTypeID(
            fqName: "kotlin.coroutines.cancellation.CancellationException"
        ))
        let sourceRaw = registerRuntimeObject(source)
        #expect(kk_is_cancellation_exception(nativeRaw) == 1)
        #expect(kk_is_cancellation_exception(sourceRaw) == 1)
        #expect(runtimeReleaseObject(nativeRaw))
        #expect(runtimeReleaseObject(sourceRaw))
        withExtendedLifetime((native, source)) {
            #expect(kk_is_cancellation_exception(nativeRaw) == 0)
            #expect(kk_is_cancellation_exception(sourceRaw) == 0)

            let wrong = registerRuntimeObject(RuntimeStringBox("not cancellation"))
            defer { _ = runtimeReleaseObject(wrong) }
            let tagged = kk_box_int(12_345)
            defer { _ = runtimeReleaseObject(tagged) }
            for raw in [wrong, tagged, 0, runtimeNullSentinelInt] {
                #expect(kk_is_cancellation_exception(raw) == 0)
                #expect(runtimeJobWrapperDebugString(raw) == nil)
            }
        }
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCoroutineContextElementTests {
    @Test func fixedAndExtraMembershipPreservesOrderedElements() {
        let dispatcher = kk_dispatcher_named(0)
        let name = kk_coroutine_name_create(runtimeMakeStringRaw("membership"))
        let job = kk_job_new()
        let handler = RuntimeExceptionHandlerBox { _, _ in }
        let handlerRaw = runtimeRegisterExceptionHandler(handler)
        let extraKey = registerRuntimeObject(RuntimeIntBox(41))
        let extraValue = registerRuntimeObject(RuntimeIntBox(42))
        let extra = RuntimeContextElementPair(key: extraKey, element: extraValue)

        let context = RuntimeCoroutineContext(
            name: "membership", exceptionHandler: handler, jobHandleRaw: job,
            nameHandleRaw: name, dispatcherHandleRaw: dispatcher,
            extras: [(key: extraKey, element: extraValue), (key: extraKey, element: extraValue)],
            elementOrder: [.job, .extra(key: extraKey, element: extraValue), .name, .exceptionHandler,
                           .extra(key: extraKey, element: extraValue), .dispatcher]
        )
        let dispatcherPair = RuntimeContextElementPair(key: kk_continuation_interceptor_key(), element: dispatcher)
        let namePair = RuntimeContextElementPair(key: kk_coroutine_name_key(), element: name)
        let handlerPair = RuntimeContextElementPair(key: kk_exception_handler_key(), element: handlerRaw)
        let jobPair = RuntimeContextElementPair(key: kk_job_key(), element: job)
        #expect(context.memberElementPairs == Set([dispatcherPair, namePair, handlerPair, jobPair, extra]))
        #expect(context.orderedElements == [jobPair, extra, namePair, handlerPair, extra, dispatcherPair])
        #expect(RuntimeCoroutineContext().memberElementPairs.isEmpty)
    }

    @Test func virtualFoldInvokesCombinedFunctionValueForEachNativeElement() throws {
        let storageRaw = kk_object_new(5, 0)
        let storage = try #require(resolveRuntimeHandle(storageRaw, as: RuntimeObjectBox.self))
        let callback: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
            raw, initial, element, thrown in
            guard let storage = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return 0 }
            storage.elements[0] += 1
            storage.elements[1] = initial
            storage.elements[2] = element
            thrown?.pointee = storage.elements[4]
            return storage.elements[4] == 0 ? storage.elements[3] : 0
        }
        var thrown = 0
        let operation = kk_function_create_2(unsafeBitCast(callback, to: Int.self), storageRaw, &thrown)
        try #require(thrown == 0 && operation != 0)
        let handler = kk_exception_handler_create(0)
        let name = kk_coroutine_name_create(runtimeMakeStringRaw("fold"))
        let dispatcherTag = kk_dispatcher_default()
        let dispatcher = kk_dispatcher_main()
        let job = kk_job_new()
        defer { _ = kk_job_cancel(job) }
        let genericInitial = kk_object_new(0, 0)
        let boxedResult = kk_box_int_static(42)
        let exception = runtimeAllocateThrowable(message: "fold callback")
        let interfaceID = runtimeStableNominalTypeID(fqName: "kotlin.coroutines.CoroutineContext.Element")
        let canonicalDefault = kk_context_get(dispatcherTag, kk_continuation_interceptor_key())
        try #require(canonicalDefault != 0 && canonicalDefault != runtimeNullSentinelInt && canonicalDefault != dispatcherTag)
        let carriers = [(handler, handler), (name, name), (dispatcherTag, canonicalDefault),
                        (dispatcher, dispatcher), (job, job)]

        for (receiver, element) in carriers {
            storage.elements = [0, 0, 0, boxedResult, 0]
            thrown = 0
            let result = runtimeSourceInterfaceCall2(receiver, genericInitial, operation,
                interfaceTypeID: interfaceID, methodSlot: 1,
                context: "Element.fold combined function value", outThrown: &thrown)
            #expect(result == boxedResult)
            #expect(thrown == 0)
            #expect(storage.elements == [1, genericInitial, element, boxedResult, 0])

            storage.elements = [0, 0, 0, boxedResult, exception]
            thrown = 0
            _ = runtimeSourceInterfaceCall2(receiver, genericInitial, operation,
                interfaceTypeID: interfaceID, methodSlot: 1,
                context: "Element.fold combined throwing function value", outThrown: &thrown)
            #expect(thrown == exception)
            #expect(storage.elements == [1, genericInitial, element, boxedResult, exception])
        }
    }

    @Test func plusAndMinusKeepSingleElementIdentity() {
        let dispatcher = kk_dispatcher_named(0)
        let name = kk_coroutine_name_create(runtimeMakeStringRaw("identity"))
        let merged = kk_context_plus(name, dispatcher)
        #expect(merged != name && merged != dispatcher)
        #expect(kk_context_get(merged, kk_coroutine_name_key()) == name)
        #expect(kk_context_get(merged, kk_continuation_interceptor_key()) == dispatcher)
        #expect(kk_context_minusKey(merged, kk_coroutine_name_key()) == dispatcher)
        #expect(kk_context_minusKey(merged, kk_continuation_interceptor_key()) == name)

        let alternate = kk_coroutine_name_create(runtimeMakeStringRaw("replaced"))
        #expect(kk_context_plus(name, alternate) == alternate)
        let empty = kk_context_minusKey(name, kk_coroutine_name_key())
        #expect(resolveToCoroutineContext(empty).orderedElements.isEmpty)
    }

    @Test(arguments: [false, true])
    func emptyContextCacheDoesNotReturnInvalidatedNominalHandle(releaseSingleton: Bool) throws {
        let emptyType = runtimeStableNominalTypeID(fqName: "kotlin.coroutines.EmptyCoroutineContext")
        let empty = kk_object_new(0, Int(emptyType))
        let name = kk_coroutine_name_create(runtimeMakeStringRaw("empty reuse"))
        let nameKey = kk_coroutine_name_key()
        var released = false
        defer {
            if !released { _ = runtimeReleaseObject(empty) }
            _ = runtimeReleaseObject(name)
        }
        #expect(resolveToCoroutineContext(empty).orderedElements.isEmpty)
        #expect(kk_context_minusKey(name, nameKey) == empty)
        #expect(kk_context_plus(name, empty) == name)

        if releaseSingleton {
            try #require(runtimeReleaseObject(empty))
            released = true
            #expect(!isRegisteredRuntimeObjectPointer(empty))
        } else {
            kk_runtime_reset_metadata()
            #expect(isRegisteredRuntimeObjectPointer(empty))
        }
        #expect(runtimeObjectTypeID(rawValue: empty) == nil)
        let emptied = kk_context_minusKey(name, nameKey)
        // In the release case the allocator can reuse an address; prove a live
        // genuine empty result before reading it rather than dereferencing the old raw.
        try #require(isRegisteredRuntimeObjectPointer(emptied))
        if !releaseSingleton { #expect(emptied != empty) }
        defer { if emptied != empty || released { _ = runtimeReleaseObject(emptied) } }
        #expect(resolveToCoroutineContext(emptied).orderedElements.isEmpty)
        #expect(kk_context_get(emptied, nameKey) == runtimeNullSentinelInt)
        #expect(runtimeRenderAnyForPrint(emptied) == "EmptyCoroutineContext")

        let next = kk_object_new(0, Int(emptyType))
        defer { _ = runtimeReleaseObject(next) }
        #expect(kk_context_minusKey(name, nameKey) == next)
        #expect(kk_context_plus(name, next) == name)
    }

    @Test func inheritedExceptionHandlerKeyPreservesNominalTypeBeforeDirectAccess() throws {
        let handler = kk_exception_handler_create(0)
        let elementTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.coroutines.CoroutineContext.Element"))
        let getterRaw = kk_itable_lookup_dynamic(handler, elementTypeID, 3)
        try #require(getterRaw != 0)
        let getter = unsafeBitCast(getterRaw, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 123
        let key = getter(handler, &thrown)
        #expect(thrown == 0)
        try #require(key != 0 && key != runtimeNullSentinelInt)

        // This suite already resets transient metadata before each test.
        // Check the inherited getter before the direct Key accessor can register its type.
        let keyType = nominalTypeToken(for: "kotlin.coroutines.CoroutineContext.Key")
        let handlerKeyType = nominalTypeToken(for: "kotlinx.coroutines.CoroutineExceptionHandler.Key")
        #expect(kk_op_is(key, keyType) == 1)
        #expect(kk_op_is(key, handlerKeyType) == 1)
        #expect(kk_op_safe_cast(key, keyType) == key)
        #expect(kk_op_is(key, nominalTypeToken(for: "kotlin.coroutines.CoroutineContext.Element")) == 0)

        #expect(key == kk_exception_handler_key())
        #expect(kk_context_get(handler, key) == handler)
        #expect(kk_context_get(handler, kk_coroutine_name_key()) == runtimeNullSentinelInt)
    }
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeRegisteredContinuationFactoryLifetimeTests {
    @Test func factoryOwnsManagedResumeCallableUntilRelease() {
        func collect() {
            let threadID = runtimeGCCurrentThreadID()
            runtimeStorage.withGCLock { state in
                clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
            }
            kk_gc_collect()
        }
        let events = kk_object_new(3, 0)
        let failure = runtimeAllocateThrowable(message: "factory failure")
        let roots = [events, failure].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        let body: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, result, thrown in
            let threadID = runtimeGCCurrentThreadID()
            runtimeStorage.withGCLock { state in
                clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
            }
            kk_gc_collect()
            // Never read a reclaimed source callable in the weak witness.
            guard resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) != nil else {
                thrown?.pointee = runtimeAllocateIllegalStateException(message: "Collected callback")
                return 0
            }
            let events = kk_array_get(receiver, 0, nil)
            _ = kk_array_set(events, 0, kk_array_get(events, 0, nil) + 1, nil)
            if runtimeResultSuccessFlag(result) != 0 {
                _ = kk_array_set(events, 1, runtimeResultValueOrNull(result), nil)
            } else {
                _ = kk_array_set(events, 2, runtimeResultExceptionOrNull(result), nil)
            }
            thrown?.pointee = 0
            return 0
        }
        // Ordinary managed Function1 objects are supported by the same
        // itable dispatch that kk_function_invoke uses for source callables.
        let callback = kk_object_new(1, 0)
        _ = kk_array_set(callback, 0, events, nil)
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.Function.Function1")
        _ = kk_object_register_itable_iface(callback, Int(typeID), 3)
        _ = kk_object_register_itable_method(callback, 3, 0, unsafeBitCast(body, to: Int.self))
        var callerRoot: RuntimeGCRootedValue? = RuntimeGCRootedValue(callback)
        defer { withExtendedLifetime(callerRoot) {} }
        let weak = kk_weak_ref_create(callback)
        let weakRoot = RuntimeGCRootedValue(weak)
        defer { withExtendedLifetime(weakRoot) {} }
        let context = kk_context_plus(0, 0)
        let contextRoot = RuntimeGCRootedValue(context)
        defer { withExtendedLifetime(contextRoot) {} }
        let continuation = kk_coroutine_continuation_factory(context, callback)
        #expect(__kk_coroutine_continuation_context(continuation) == context)
        callerRoot = nil
        collect()
        let live = kk_weak_ref_get(weak) != runtimeNullSentinelInt
        #expect(live)
        // On the old failing path, release the valid owner without invoking
        // the dead callable. Keep native owner lifetime distinct from GC.
        if live {
            collect()
            let stillLive = kk_weak_ref_get(weak) != runtimeNullSentinelInt
            #expect(stillLive)
            if stillLive {
                var thrown = 0
                __kk_coroutine_continuation_resume_with(continuation, runtimeResultSuccess(42), &thrown)
                #expect(thrown == 0)
                __kk_coroutine_continuation_resume_with(continuation, runtimeResultFailure(failure), &thrown)
                #expect(thrown == 0)
                #expect(kk_array_get(events, 0, nil) == 2)
                #expect(kk_array_get(events, 1, nil) == 42)
                #expect(kk_array_get(events, 2, nil) == failure)
            }
        }
        #expect(kk_object_release(continuation) == 1)
        collect()
        #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCompletableCoroutinesTests {
    private func makeWrapper(parent: Int = runtimeNullSentinelInt) -> Int {
        let wrapper = runtimeRegisterObject(RuntimeObjectBox(length: 0, classID: 1))
        _ = __kk_job_bind_wrapper(wrapper, kk_job_new(), parent)
        return wrapper
    }

    @Test
    func hierarchyQueriesPreserveSourceWrapperIdentity() throws {
        let parent = makeWrapper()
        let child = makeWrapper(parent: parent)
        #expect(__kk_job_parent(child) == parent)
        let children = try #require(runtimeListBox(from: __kk_job_children(parent)))
        #expect(children.elements == [child])
        #expect(kk_job_complete(child, kk_box_unit(0)) == 1)
        #expect(__kk_job_parent(child) == runtimeNullSentinelInt)
        #expect(try #require(runtimeListBox(from: __kk_job_children(parent))).elements.isEmpty)
    }

    @Test
    func completionQueriesRejectIncompleteAndPreserveResults() {
        let wrapper = makeWrapper()
        var thrown = 0
        #expect(__kk_deferred_get_completed(wrapper, &thrown) == 0)
        #expect(thrown != 0)
        #expect(__kk_deferred_completion_exception(wrapper, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        #expect(kk_job_complete(wrapper, 42) == 1)
        #expect(kk_job_complete(wrapper, 99) == 0)
        #expect(__kk_deferred_get_completed(wrapper, &thrown) == 42)
        #expect(thrown == 0)
        #expect(kk_job_is_cancelled(wrapper) == 0)
        #expect(__kk_deferred_completion_exception(wrapper, &thrown) == runtimeNullSentinelInt)
        #expect(kk_job_is_completed(wrapper) == 1)
        #expect(kk_job_is_active(wrapper) == 0)
    }

    @Test
    func suspendedAwaitPropagatesExceptionalCompletion() throws {
        let wrapper = makeWrapper()
        let continuation = kk_coroutine_continuation_new(9310)
        defer { _ = kk_coroutine_state_exit(continuation, 0) }
        let state = try #require(runtimeContinuationState(from: continuation))
        #expect(kk_kxmini_async_await(wrapper, continuation) == Int(bitPattern: kk_coroutine_suspended()))
        let failure = runtimeAllocateIllegalStateException(message: "failed")
        #expect(kk_job_complete_exceptionally(wrapper, failure) == 1)
        #expect(state.thrownException == failure)
        #expect(kk_job_is_cancelled(wrapper) == 1)
        var thrown = 0
        #expect(__kk_deferred_get_completed(wrapper, &thrown) == 0)
        #expect(thrown == failure)
        #expect(__kk_deferred_completion_exception(wrapper, &thrown) == failure)
        #expect(thrown == 0)
        let completedContinuation = kk_coroutine_continuation_new(9311)
        defer { _ = kk_coroutine_state_exit(completedContinuation, 0) }
        let completedState = try #require(runtimeContinuationState(from: completedContinuation))
        #expect(kk_kxmini_async_await(wrapper, completedContinuation) == Int(bitPattern: kk_coroutine_suspended()))
        #expect(completedState.thrownException == failure)
    }

    @Test
    func parentCancellationCompletesBodylessChildrenImmediately() {
        let parent = makeWrapper()
        let child = makeWrapper(parent: parent)
        _ = kk_job_cancel(parent)
        #expect(kk_job_is_cancelled(child) == 1)
        #expect(kk_job_is_completed(child) == 1)
        #expect(kk_job_complete(child, 42) == 0)
        let lateChild = makeWrapper(parent: parent)
        #expect(kk_job_is_cancelled(lateChild) == 1)
        #expect(kk_job_is_completed(lateChild) == 1)
    }

    @Test
    func childFailuresCancelOrdinaryButNotSupervisorParents() {
        let failure = runtimeAllocateIllegalStateException(message: "failure")
        let parent = makeWrapper()
        let child = makeWrapper(parent: parent)
        _ = kk_job_complete_exceptionally(child, failure)
        #expect(kk_job_is_cancelled(parent) == 1)
        let supervisor = kk_supervisor_job_new()
        let supervisedChild = makeWrapper(parent: supervisor)
        _ = kk_job_complete_exceptionally(supervisedChild, failure)
        #expect(kk_job_is_active(supervisor) == 1)
        let cancellationParent = makeWrapper()
        let cancellationChild = makeWrapper(parent: cancellationParent)
        _ = kk_job_complete_exceptionally(cancellationChild, runtimeAllocateCancellationException())
        #expect(kk_job_is_active(cancellationParent) == 1)
    }

    @Test
    func completionQueriesAlsoSupportLegacyAsyncHandles() {
        let task = RuntimeAsyncTask()
        let handle = runtimeRegisterObject(task)
        task.complete(with: 17)
        var thrown = 0
        #expect(__kk_deferred_get_completed(handle, &thrown) == 17)
        #expect(thrown == 0)
        task.cancel()
        #expect(__kk_deferred_get_completed(handle, &thrown) == 17)
        #expect(thrown == 0)
        #expect(__kk_deferred_completion_exception(handle, &thrown) == runtimeNullSentinelInt)
        let failedTask = RuntimeAsyncTask()
        let failedHandle = runtimeRegisterObject(failedTask)
        let failure = runtimeAllocateIllegalStateException(message: "async failed")
        failedTask.completeExceptionally(with: failure)
        #expect(__kk_deferred_get_completed(failedHandle, &thrown) == 0)
        #expect(thrown == failure)
        #expect(__kk_deferred_completion_exception(failedHandle, &thrown) == failure)
        #expect(thrown == 0)
        let cancelledTask = RuntimeAsyncTask()
        let cancelledHandle = runtimeRegisterObject(cancelledTask)
        cancelledTask.cancel()
        #expect(__kk_deferred_get_completed(cancelledHandle, &thrown) == 0)
        #expect(thrown != 0)
        let cancellation = thrown
        #expect(__kk_deferred_completion_exception(cancelledHandle, &thrown) == cancellation)
        #expect(thrown == 0)
    }
}
