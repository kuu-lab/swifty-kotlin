import Foundation
@testable import Runtime
import RuntimeABI
import Testing

private let seqID = runtimeStableNominalTypeID(fqName: "kotlin.sequences.Sequence")
private let iterID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterator")
private let sequenceID = 734489

// Trace box is rooted by the driver and owned from both source/iterator.
private func trace(_ box: Int, _ code: Int) {
    let count = kk_array_get(box, 0, nil)
    _ = kk_array_set(box, 1 + count, code, nil)
    _ = kk_array_set(box, 0, count + 1, nil)
}
private func traceName(_ code: Int) -> String {
    switch code {
    case 1: return "before"
    case 2: return "delegate"
    case 3: return "acquire"
    case 4: return "after"
    case 10...12: return "has:\(code-10)"
    case 20...22: return "next:\(code-20)"
    default: return "unknown:\(code)"
    }
}
private let acquire: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { src, thrown in
    trace(kk_array_get(src, 1, nil), 3)
    thrown?.pointee = 0
    return kk_array_get(src, 0, nil)
}
private let has: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { it, thrown in
    let i = kk_array_get(it, 0, nil)
    trace(kk_array_get(it, 1, nil), 10+i)
    if i == 1 && kk_array_get(it, 3, nil) == 0 && kk_array_get(it, 4, nil) == 0 {
        _ = kk_array_set(it, 4, 1, nil)
        thrown?.pointee = kk_array_get(it, 2, nil)
        return 0
    }
    thrown?.pointee = 0
    return i < 2 ? 1 : 0
}
private let next: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { it, thrown in
    let i = kk_array_get(it, 0, nil)
    trace(kk_array_get(it, 1, nil), 20+i)
    if i == 1 && kk_array_get(it, 3, nil) == 1 && kk_array_get(it, 4, nil) == 0 {
        _ = kk_array_set(it, 4, 1, nil)
        thrown?.pointee = kk_array_get(it, 2, nil)
        return 0
    }
    _ = kk_array_set(it, 0, i+1, nil)
    thrown?.pointee = 0
    return 9+i
}
private func makeSource(traceBox: Int, cause: Int, failNext: Bool) -> (source: Int, iterator: Int) {
    let it = kk_object_new(5, 0)
    let itRoot = RuntimeGCRootedValue(it)
    defer { withExtendedLifetime(itRoot) {} }
    for (i, value) in [0,traceBox,cause,failNext ? 1 : 0,0].enumerated() {
        _ = kk_array_set(it, i, value, nil)
    }
    runtimeRegisterObjectType(rawValue: it, classID: iterID)
    _ = kk_object_register_itable_iface(it, Int(iterID), 0)
    _ = kk_object_register_itable_method(it, 0, 0, unsafeBitCast(has, to: Int.self))
    _ = kk_object_register_itable_method(it, 0, 1, unsafeBitCast(next, to: Int.self))
    let src = kk_object_new(2, 0)
    _ = kk_array_set(src, 0, it, nil)
    _ = kk_array_set(src, 1, traceBox, nil)
    runtimeRegisterObjectType(rawValue: src, classID: seqID)
    _ = kk_object_register_itable_iface(src, Int(seqID), 0)
    _ = kk_object_register_itable_method(src, 0, 0, unsafeBitCast(acquire, to: Int.self))
    return (src, it)
}
private func legacyProducer(_ src: Int, _ builder: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    let box = kk_array_get(src, 1, nil)
    trace(box, 1)
    _ = __kk_sequence_builder_yield(builder, 1)
    trace(box, 2)
    _ = __kk_sequence_builder_yieldAll_checked(builder, src, thrown)
    if thrown?.pointee == 0 {
        trace(box, 4)
        _ = __kk_sequence_builder_yield(builder, 99)
    }
    return 0
}
private let seqLegacy: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { src, builder, thrown in
    legacyProducer(src, builder, thrown)
}
private func cpsProducer(_ continuation: Int, _ thrown: UnsafeMutablePointer<Int>?, _ fnID: Int) -> Int {
    let src = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
    let box = kk_array_get(src, 1, nil)
    switch kk_coroutine_state_enter(continuation, fnID) {
    case 0:
        trace(box, 1)
        _ = kk_coroutine_state_set_label(continuation, 1)
        return __kk_sequence_builder_yield(builder, 1)
    case 1:
        trace(box, 2)
        _ = kk_coroutine_state_set_label(continuation, 2)
        let result = __kk_sequence_builder_yieldAll_checked(builder, src, thrown)
        if result == Int(bitPattern: kk_coroutine_suspended()) || thrown?.pointee != 0 { return result }
        fallthrough
    case 2:
        trace(box, 4)
        _ = kk_coroutine_state_set_label(continuation, 3)
        return __kk_sequence_builder_yield(builder, 99)
    default:
        return kk_coroutine_state_exit(continuation, 0)
    }
}
private let seqCPS: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { cont, thrown in
    cpsProducer(cont, thrown, sequenceID)
}
// Exact callback traces are derived from the pinned Kotlin 2.4.20
// SequenceBuilderIterator: hasNext caches readiness, next consumes only
// after that probe; failures from the delegate are not producer failures.
private let iteratorYieldAllFunctionID = 734_400
private let iteratorClosureEnvFunctionID = 734_401
private let iteratorYieldAllEntry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, thrown in
    // Suspend-entry launcher ABI: slot 0 is the closure environment, slot 1
    // the SequenceScope receiver (KUU-1359).
    let source = Int(kk_coroutine_launcher_arg_get(continuation, 0))
    let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
    switch kk_coroutine_state_enter(continuation, iteratorYieldAllFunctionID) {
    case 0:
        _ = kk_coroutine_state_set_label(continuation, 1)
        let result = __kk_sequence_builder_yieldAll_checked(builder, source, thrown)
        if result == Int(bitPattern: kk_coroutine_suspended()) { return result }
        fallthrough
    case 1:
        _ = kk_coroutine_state_set_label(continuation, 2)
        return __kk_sequence_builder_yield(builder, 99)
    default:
        return kk_coroutine_state_exit(continuation, 0)
    }
}

extension RuntimeSequenceTests {
    @Test
    func iteratorYieldAllLegacyResumesAfterDelegate() {
        let producer: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            let source = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3]))
            _ = __kk_sequence_builder_yieldAll_checked(builder, source, thrown)
            _ = __kk_sequence_builder_yield(builder, 4)
            return 0
        }
        let iterator = __kk_iterator_builder_build(unsafeBitCast(producer, to: Int.self))
        var thrown = 0
        for value in 1...4 {
            #expect(kk_iterator_next(iterator, &thrown) == value)
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
        for _ in 0..<2 {
            #expect(kk_iterator_next(iterator, &thrown) == 0)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.NoSuchElementException")
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test(arguments: [false, true])
    func iteratorYieldAllCPSResumesAfterEntireDelegate(empty: Bool) {
        let source = registerRuntimeObject(RuntimeListBox(elements: empty ? [] : [1, 2, 3]))
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(iteratorYieldAllEntry, to: Int.self), iteratorYieldAllFunctionID, source
        )
        var thrown = 0
        for value in (empty ? [] : [1, 2, 3]) + [99] {
            #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
            #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
            #expect(kk_iterator_next(iterator, &thrown) == value)
            #expect(thrown == 0)
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
        for _ in 0..<2 {
            #expect(kk_iterator_next(iterator, &thrown) == 0)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.NoSuchElementException")
        }
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func iteratorYieldAllCPSAcceptsRuntimeRange() {
        let source = kk_op_rangeTo(1, 3)
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(iteratorYieldAllEntry, to: Int.self), iteratorYieldAllFunctionID, source
        )
        var thrown = 0
        for value in 1...3 {
            #expect(kk_unbox_int(kk_iterator_next(iterator, &thrown)) == value)
        }
        #expect(kk_iterator_next(iterator, &thrown) == 99)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func iteratorBuilderCPSDeliversClosureEnvironment() {
        // KUU-1359: the CPS producer's launcher ABI is (closureRaw, receiver) —
        // slot 0 carries the builder lambda's environment, slot 1 the
        // SequenceScope handle. Entries that capture external state read their
        // captures through slot 0.
        let captured = kk_box_int(123)
        let entry: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, _ in
            let env = Int(kk_coroutine_launcher_arg_get(continuation, 0))
            let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
            switch kk_coroutine_state_enter(continuation, iteratorClosureEnvFunctionID) {
            case 0:
                _ = kk_coroutine_state_set_label(continuation, 1)
                return __kk_iterator_builder_yield(builder, env)
            default:
                return kk_coroutine_state_exit(continuation, 0)
            }
        }
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(entry, to: Int.self), iteratorClosureEnvFunctionID, captured
        )
        var thrown = 0
        #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
        #expect(kk_unbox_int(kk_iterator_next(iterator, &thrown)) == 123)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test(arguments: [false, true])
    func iteratorBuilderYieldResumesBeforeDeliveringFailure(usesCPS: Bool) {
        let legacy: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            let failure = runtimeAllocateIllegalArgumentException(message: "after yield")
            let root = RuntimeGCRootedValue(failure)
            defer { withExtendedLifetime(root) {} }
            let result = __kk_iterator_builder_yield(builder, failure)
            thrown?.pointee = result == 0 ? failure
                : runtimeAllocateIllegalStateException(message: "legacy yield result")
            return 0
        }
        let cps: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { continuation, thrown in
            let failure = Int(kk_coroutine_launcher_arg_get(continuation, 0))
            let builder = Int(kk_coroutine_launcher_arg_get(continuation, 1))
            switch kk_coroutine_state_enter(continuation, 734_409) {
            case 0:
                _ = kk_coroutine_state_set_label(continuation, 1)
                let result = __kk_iterator_builder_yield(builder, failure)
                if result == Int(bitPattern: kk_coroutine_suspended()) { return result }
                thrown?.pointee = runtimeAllocateIllegalStateException(message: "CPS yield result")
                return 0
            default:
                thrown?.pointee = failure
                return 0
            }
        }
        let failure = runtimeAllocateIllegalArgumentException(message: "after yield")
        let root = RuntimeGCRootedValue(failure)
        defer { withExtendedLifetime(root) {} }
        let iterator = usesCPS
            ? __kk_iterator_builder_build_coro(unsafeBitCast(cps, to: Int.self), 734_409, failure)
            : __kk_iterator_builder_build(unsafeBitCast(legacy, to: Int.self))
        var thrown = failure
        #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 1)
        #expect(thrown == 0)
        let value = kk_iterator_next(iterator, &thrown)
        let valueRoot = RuntimeGCRootedValue(value)
        defer { withExtendedLifetime(valueRoot) {} }
        #expect(runtimeThrowableBox(from: value)?.message == "after yield")
        if usesCPS { #expect(value == failure) }
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(thrown == value)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalStateException")
    }

    @Test
    func iteratorBuilderYieldHasNoDirectThrownResultChannel() throws {
        let name = "__kk_iterator_builder_yield"
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(spec.parameters.map(\.name) == ["builderRaw", "value"])
        #expect(spec.parameterTypeStrings == ["intptr_t", "intptr_t"])
        #expect(spec.returnType == .intptr)
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        let extern = try #require(RuntimeABIExterns.externDecl(named: name))
        #expect(extern.parameterTypes == spec.parameterTypeStrings)
        let checked = try #require(RuntimeABISpec.byName["__kk_sequence_builder_yieldAll_checked"])
        #expect(checked.isThrowing)
        #expect(checked.parameters.last?.name == "outThrown")
    }

    @Test
    func iteratorYieldAllCPSKeepsNestedIteratorLazyAndPropagatesFailure() throws {
        let inner: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { builder, thrown in
            _ = __kk_sequence_builder_yield(builder, 7)
            thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "delegate failed")
            return 0
        }
        let source = __kk_iterator_builder_build(unsafeBitCast(inner, to: Int.self))
        let iterator = __kk_iterator_builder_build_coro(
            unsafeBitCast(iteratorYieldAllEntry, to: Int.self), iteratorYieldAllFunctionID, source
        )
        var thrown = 0
        #expect(kk_iterator_next(iterator, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        let error = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(error.message == "delegate failed")
        #expect(kk_iterator_hasNext(iterator, &thrown) == 0)
        let failed = try #require(resolveRuntimeHandle(thrown, as: RuntimeThrowableBox.self))
        #expect(failed.exceptionFQName == "kotlin.IllegalStateException")
    }
}

extension RuntimeSequenceTests {
    @Test(arguments: [false, true], [false, true])
    func delegateRetryPreservesCauseReadinessAndCallbackOrder(usesCPS: Bool, failNext: Bool) {
        let box = kk_object_new(32, 0)
        let cause = runtimeAllocateIllegalArgumentException(message: "cause")
        let boxRoot = RuntimeGCRootedValue(box)
        let causeRoot = RuntimeGCRootedValue(cause)
        defer { withExtendedLifetime(boxRoot) {}; withExtendedLifetime(causeRoot) {} }
        _ = kk_array_set(box, 0, 0, nil)
        let src = makeSource(traceBox: box, cause: cause, failNext: failNext).source
        let srcRoot = RuntimeGCRootedValue(src)
        defer { withExtendedLifetime(srcRoot) {} }
        let builder = usesCPS
            ? __kk_sequence_builder_build_coro(unsafeBitCast(seqCPS, to: Int.self), sequenceID, src)
            : __kk_sequence_builder_build(unsafeBitCast(seqLegacy, to: Int.self), src)
        let builderRoot = RuntimeGCRootedValue(builder)
        defer { withExtendedLifetime(builderRoot) {} }
        var thrown = 0
        let it = kk_sequence_box_iterator(builder, &thrown)
        let itRoot = RuntimeGCRootedValue(it)
        defer { withExtendedLifetime(itRoot) {} }
        #expect(thrown == 0)
        func read(_ tag: String, nextCall: Bool) -> String {
            thrown = -1
            let value = nextCall ? kk_iterator_next(it, &thrown) : kk_iterator_hasNext(it, &thrown)
            let result: String
            if thrown == cause { result = "cause" }
            else if thrown != 0 {
                result = runtimeThrowableBox(from: thrown)?.exceptionFQName
                    .split(separator: ".").last.map(String.init) ?? "unknown"
            } else {
                result = nextCall ? String(kk_unbox_int(value)) : (value == 0 ? "false" : "true")
            }
            let count = kk_array_get(box, 0, nil)
            let events = (0..<count).map { traceName(kk_array_get(box, $0+1, nil)) }.joined(separator: "|")
            _ = kk_array_set(box, 0, 0, nil)
            return "\(tag)=\(result),trace=\(events)"
        }
        let actual = [
            read("h0", nextCall: false), read("h0again", nextCall: false),
            read("n0", nextCall: true), read("h1", nextCall: false),
            read("h1again", nextCall: false), read("n1", nextCall: true),
            read("h2", nextCall: false), read("h2again", nextCall: false),
            read("n2", nextCall: true), read("n2again", nextCall: true),
            read("h3", nextCall: false), read("n3", nextCall: true),
            read("end", nextCall: false),
        ]
        let prefix = [
            "h0=true,trace=before", "h0again=true,trace=", "n0=1,trace=",
            "h1=true,trace=delegate|acquire|has:0", "h1again=true,trace=", "n1=9,trace=next:0",
        ]
        let suffix = failNext ? [
            "h2=true,trace=has:1", "h2again=true,trace=", "n2=cause,trace=next:1",
            "n2again=10,trace=has:1|next:1", "h3=true,trace=has:2|after",
            "n3=99,trace=", "end=false,trace=",
        ] : [
            "h2=cause,trace=has:1", "h2again=true,trace=has:1", "n2=10,trace=next:1",
            "n2again=99,trace=has:2|after", "h3=false,trace=",
            "n3=NoSuchElementException,trace=", "end=false,trace=",
        ]
        #expect(actual == prefix + suffix)
    }

    @Test(arguments: [false, true], [false, true])
    func delegateRetryRetainsUnownedIteratorUntilExhaustionOrOwnerRelease(usesCPS: Bool, releaseOwner: Bool) {
        let box = kk_object_new(32, 0)
        let cause = runtimeAllocateIllegalArgumentException(message: "cause")
        let roots = [box, cause].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        _ = kk_array_set(box, 0, 0, nil)
        let source = makeSource(traceBox: box, cause: cause, failNext: false)
        let sourceRoot = RuntimeGCRootedValue(source.source)
        let weak = kk_weak_ref_create(source.iterator)
        let weakRoot = RuntimeGCRootedValue(weak)
        defer { withExtendedLifetime(sourceRoot) {}; withExtendedLifetime(weakRoot) {} }
        let builder = usesCPS
            ? __kk_sequence_builder_build_coro(unsafeBitCast(seqCPS, to: Int.self), sequenceID, source.source)
            : __kk_sequence_builder_build(unsafeBitCast(seqLegacy, to: Int.self), source.source)
        let builderRoot = RuntimeGCRootedValue(builder)
        var thrown = 0
        let it = kk_sequence_box_iterator(builder, &thrown)
        var itRoot: RuntimeGCRootedValue? = RuntimeGCRootedValue(it)
        defer { withExtendedLifetime(builderRoot) {}; withExtendedLifetime(itRoot) {} }
        #expect(kk_iterator_next(it, &thrown) == 1)
        #expect(kk_iterator_next(it, &thrown) == 9)
        #expect(kk_iterator_hasNext(it, &thrown) == 0 && thrown == cause)
        // The live builder is now the sole owner of the delegated iterator.
        _ = kk_array_set(source.source, 0, 0, nil)
        func collect() {
            runtimeStorage.withGCLock { state in
                clearTransientReturnHandoffsLocked(threadID: runtimeGCCurrentThreadID(), state: &state)
            }
            kk_gc_collect()
        }
        collect()
        let live = kk_weak_ref_get(weak) != runtimeNullSentinelInt
        #expect(live)
        // Do not invoke a collected raw handle on a failing baseline.
        guard live else { return }
        if releaseOwner {
            // Native registered iterator boxes are explicitly retained, not
            // swept as managed source objects. Release the valid registered
            // consumer after dropping the test root; never use its handle again.
            // The suspended producer must not retain the delegate's root.
            itRoot = nil
            #expect(runtimeSequenceIteratorBox(from: it) != nil)
            let released = kk_object_release(it)
            #expect(released == 1)
            guard released == 1 else { return }
            collect()
            collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            return
        }
        #expect(kk_iterator_hasNext(it, &thrown) == 1 && thrown == 0)
        guard thrown == 0 else { return }
        #expect(kk_iterator_next(it, &thrown) == 10 && thrown == 0)
        #expect(kk_iterator_next(it, &thrown) == 99 && thrown == 0)
        #expect(kk_iterator_hasNext(it, &thrown) == 0 && thrown == 0)
        collect()
        #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
    }

    @Test(arguments: [false, true], [false, true])
    func delegateRetryKeepsNilCallerSlotSafe(usesCPS: Bool, failNext: Bool) {
        let box = kk_object_new(32, 0)
        let cause = runtimeAllocateIllegalArgumentException(message: "cause")
        let roots = [box, cause].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        _ = kk_array_set(box, 0, 0, nil)
        let source = makeSource(traceBox: box, cause: cause, failNext: failNext).source
        let sourceRoot = RuntimeGCRootedValue(source)
        let builder = usesCPS
            ? __kk_sequence_builder_build_coro(unsafeBitCast(seqCPS, to: Int.self), sequenceID, source)
            : __kk_sequence_builder_build(unsafeBitCast(seqLegacy, to: Int.self), source)
        let builderRoot = RuntimeGCRootedValue(builder)
        var thrown = 0
        let it = kk_sequence_box_iterator(builder, &thrown)
        let itRoot = RuntimeGCRootedValue(it)
        defer {
            withExtendedLifetime(sourceRoot) {}
            withExtendedLifetime(builderRoot) {}
            withExtendedLifetime(itRoot) {}
        }
        #expect(kk_iterator_next(it, nil) == 1)
        #expect(kk_iterator_next(it, nil) == 9)
        // The outer raw call has no exception slot. The delegate must still
        // receive a real checked slot; no callback error may trap here.
        let result = failNext ? kk_iterator_next(it, nil) : kk_iterator_hasNext(it, nil)
        #expect(result == 0)
        func events() -> [String] {
            (0..<kk_array_get(box, 0, nil)).map { traceName(kk_array_get(box, $0+1, nil)) }
        }
        let prefix = ["before", "delegate", "acquire", "has:0", "next:0", "has:1"]
            + (failNext ? ["next:1"] : [])
        #expect(events() == prefix)
        _ = kk_array_set(box, 0, 0, nil)
        let retry = kk_iterator_hasNext(it, &thrown)
        #expect(retry == 1 && thrown == 0)
        guard retry == 1, thrown == 0 else { return }
        #expect(kk_iterator_next(it, &thrown) == 10 && thrown == 0)
        #expect(kk_iterator_next(it, &thrown) == 99 && thrown == 0)
        #expect(kk_iterator_hasNext(it, &thrown) == 0 && thrown == 0)
        #expect(events() == ["has:1", "next:1", "has:2", "after"])
    }
}
