@testable import Runtime
import Testing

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
