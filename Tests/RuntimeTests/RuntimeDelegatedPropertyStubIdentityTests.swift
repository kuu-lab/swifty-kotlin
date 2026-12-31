import Dispatch
import Foundation
@testable import Runtime
import Testing

// These deliberately unregistered contexts run the actual production cache
// algorithm with their own locks, keys and scalar values.
private final class DelegatedPropertyCacheFixture: RuntimeDelegatedPropertyStubCacheContext, @unchecked Sendable {
    private let reservation = NSLock()
    private let metadata = NSLock()
    private var values: [String: Int] = [:]
    private var factories = 0
    private let seed: Int

    init(seed: Int) { self.seed = seed }

    func withReservation<R>(_ body: () -> R) -> R {
        reservation.lock()
        defer { reservation.unlock() }
        return body()
    }

    func lookup(_ key: String) -> Int? {
        metadata.lock()
        defer { metadata.unlock() }
        return values[key]
    }

    func insert(_ value: Int, for key: String) -> Int {
        metadata.lock()
        defer { metadata.unlock() }
        values[key] = value
        return value
    }

    // Called only by the factory while the reservation is held.
    func makeValue() -> Int {
        factories += 1
        return seed + factories
    }

    var factoryCount: Int { withReservation { factories } }
}

@Suite
struct RuntimeDelegatedPropertyCacheContextTests {
    @Test
    func independentContextsPreserveIdentityNamespacesAndTeardown() {
        var first: DelegatedPropertyCacheFixture? = DelegatedPropertyCacheFixture(seed: 0)
        weak var firstOwner = first
        let second = DelegatedPropertyCacheFixture(seed: 100)
        func use(_ context: DelegatedPropertyCacheFixture, local: Bool = false, identity: String) -> Int {
            context.getOrCreate(identity: identity, local: local) { context.makeValue() }
        }
        if let first {
            #expect(use(first, identity: "member:p") == 1)
            #expect(use(first, identity: "member:p") == 1)
            #expect(use(first, local: true, identity: "member:p") == 2)
            #expect(use(first, identity: "getter:p") == 3)
            #expect(use(first, local: true, identity: "member:p") == 2)
            #expect(first.factoryCount == 3)
        }
        #expect(use(second, identity: "member:p") == 101)
        #expect(use(second, local: true, identity: "member:p") == 102)
        first = nil
        #expect(firstOwner == nil)
        #expect(use(second, identity: "member:p") == 101)
        #expect(second.factoryCount == 2)
    }

    @Test
    func concurrentSameIdentityCreatesExactlyOneValuePerContext() {
        let first = DelegatedPropertyCacheFixture(seed: 0)
        let second = DelegatedPropertyCacheFixture(seed: 100)
        DispatchQueue.concurrentPerform(iterations: 32) { i in
            let context = i.isMultiple(of: 2) ? first : second
            let expected = i.isMultiple(of: 2) ? 1 : 101
            #expect(context.getOrCreate(identity: "shared") { context.makeValue() } == expected)
        }
        #expect(first.factoryCount == 1)
        #expect(second.factoryCount == 1)
    }
}

@Suite(.serialized)
struct RuntimeDelegatedPropertyStubCacheTests {
    @Test
    func reusesStubForTheSameDelegatedPropertyIdentity() {
        let identity = "test-delegated-property-\(UUID().uuidString)"
        let nameRaw = runtimeString("value")
        let returnTypeRaw = runtimeString("String")
        let identityRaw = runtimeString(identity)

        let first = kk_kproperty_stub_create_cached(nameRaw, returnTypeRaw, identityRaw)
        let second = kk_kproperty_stub_create_cached(nameRaw, returnTypeRaw, identityRaw)

        #expect(first == second)
    }

    @Test
    func typedAndPlainStubsShareIdentityButLocalStubIsSeparate() {
        let identity = runtimeString("test-delegated-shared-\(UUID().uuidString)")
        let name = runtimeString("value")
        let returnType = runtimeString("String")
        let plain = kk_kproperty_stub_create_cached(name, returnType, identity)
        let typed = kk_kproperty_stub_create_cached_typed(name, returnType, identity, 0, 1, 0)
        let local = kk_kproperty_stub_create_local(name, returnType, identity, 0)
        #expect(plain == typed)
        #expect(local != plain)
        #expect(kk_kproperty_stub_create_local(name, returnType, identity, 0) == local)
    }

}

import Foundation
@testable import Runtime
import Testing

@Suite(.serialized)
struct RuntimeLocalDelegatedPropertyStubTests {
    // KUU-2947: a `val/var x by Delegate()` declared inside a function hands
    // getValue/setValue a KProperty0 (KMutableProperty0 for `var`) stub — the
    // JVM's PropertyReference0Impl/MutablePropertyReference0Impl — whose
    // accessor members throw a catchable UnsupportedOperationException.

    private let kProperty0TypeID = Int(kProperty0RuntimeTypeID)
    private let kMutableProperty0TypeID = Int(kMutableProperty0RuntimeTypeID)
    @Test
    func varStubIsKMutableProperty0AndKProperty0() {
        let stub = makeStub(isMutable: 1)
        #expect(kk_op_is(stub, nominalTypeToken(for: "kotlin.reflect.KMutableProperty0")) == 1)
        #expect(kk_op_is(stub, nominalTypeToken(for: "kotlin.reflect.KProperty0")) == 1)
        #expect(kk_op_is(stub, nominalTypeToken(for: "kotlin.reflect.KMutableProperty")) == 1)
        #expect(kk_op_is(stub, nominalTypeToken(for: "kotlin.reflect.KProperty")) == 1)
        #expect(kk_op_is(stub, nominalTypeToken(for: "kotlin.reflect.KMutableProperty1")) == 0)
    }

    @Test(arguments: [0, 1])
    func cachedAndUncachedLocalFactoriesKeepNominalAndFirstIdentity(isMutable: Int) throws {
        let name = runtimeString("localValue")
        let resultType = runtimeString("String")
        let identity = runtimeString("local-factory-\(UUID().uuidString)")
        let cached = kk_kproperty_stub_create_local(name, resultType, identity, isMutable)
        let repeated = kk_kproperty_stub_create_local(
            runtimeString("other"), runtimeString("Int"), identity, 1 - isMutable
        )
        let uncached = kk_kproperty_stub_create_local(name, resultType, runtimeNullSentinelInt, isMutable)
        let another = kk_kproperty_stub_create_local(name, resultType, runtimeNullSentinelInt, isMutable)
        #expect(cached == repeated)
        #expect(cached != uncached && uncached != another && cached != another)

        for raw in [cached, repeated, uncached, another] {
            let stub = try #require(runtimeReflectionObject(from: raw, as: RuntimeKPropertyStub.self))
            #expect(stub.name == name && stub.returnType == resultType)
            #expect(stub.isMutable == (isMutable != 0) && stub.isLocalDelegated)
            #expect(kk_op_is(raw, nominalTypeToken(for: "kotlin.reflect.KProperty0")) == 1)
            #expect(kk_op_is(raw, nominalTypeToken(for: "kotlin.reflect.KMutableProperty0")) == isMutable)
            #expect(kk_itable_lookup_dynamic(raw, kProperty0TypeID, 0) != 0)
            #expect(kk_itable_lookup_dynamic(raw, kProperty0TypeID, 1) != 0)
            #expect(kk_itable_lookup_dynamic(raw, kProperty0TypeID, 2) != 0)
            if isMutable != 0 {
                #expect(kk_itable_lookup_dynamic(raw, kMutableProperty0TypeID, 0) != 0)
            }
        }
    }

    @Test
    func memberStyleCachedStubIsNotKProperty0() {
        let identity = "member-delegated-\(UUID().uuidString)"
        let stub = kk_kproperty_stub_create_cached(
            runtimeString("value"), runtimeString("String"), runtimeString(identity)
        )
        #expect(kk_op_is(stub, nominalTypeToken(for: "kotlin.reflect.KProperty0")) == 0)
        #expect(kk_op_is(stub, nominalTypeToken(for: "kotlin.reflect.KProperty")) == 1)
    }

    @Test
    func getInvokeAndSetThrowUnsupportedOperationException() throws {
        let stub = makeStub(isMutable: 0)
        for methodSlot in [0, 2] { // get, invoke
            let fnPtr = kk_itable_lookup_dynamic(stub, kProperty0TypeID, methodSlot)
            #expect(fnPtr != 0)
            let fn = unsafeBitCast(
                fnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
            )
            var thrown = runtimeAllocateThrowable(message: "stale")
            #expect(fn(stub, &thrown) == runtimeNullSentinelInt)
            let throwable = try requireThrownBox(thrown)
            #expect(throwable is RuntimeUnsupportedOperationExceptionBox)
            #expect(throwable.message == "call/callBy are not supported for this declaration.")
            #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.UnsupportedOperationException")) == 1)
            #expect(fn(stub, nil) == runtimeNullSentinelInt)
        }

        let mutableStub = makeStub(isMutable: 1)
        let setPtr = kk_itable_lookup_dynamic(mutableStub, kMutableProperty0TypeID, 0)
        #expect(setPtr != 0)
        let setFn = unsafeBitCast(
            setPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        var thrown = runtimeAllocateThrowable(message: "stale")
        #expect(setFn(mutableStub, 0, &thrown) == runtimeNullSentinelInt)
        let throwable = try requireThrownBox(thrown)
        #expect(throwable is RuntimeUnsupportedOperationExceptionBox)
        #expect(throwable.message == "call/callBy are not supported for this declaration.")
        #expect(setFn(mutableStub, 0, nil) == runtimeNullSentinelInt)
    }

    @Test
    func getDelegateReturnsNullWithoutThrowing() throws {
        let stub = makeStub(isMutable: 0)
        let fnPtr = kk_itable_lookup_dynamic(stub, kProperty0TypeID, 1)
        #expect(fnPtr != 0)
        let fn = unsafeBitCast(
            fnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        var thrown = runtimeAllocateThrowable(message: "stale")
        let result = fn(stub, &thrown)
        #expect(thrown == 0)
        #expect(result == runtimeNullSentinelInt)
        #expect(fn(stub, nil) == runtimeNullSentinelInt)
    }

    @Test
    func kproperty0GetDispatchesThroughRegisteredItable() throws {
        // KUU-3693: `KProperty0.get` on a local delegated stub must reach the
        // registered itable entry, which raises the same
        // UnsupportedOperationException the JVM throws for local delegated
        // references — instead of the blanket stub rejection used below.
        for isMutable in [0, 1] {
            let stub = makeStub(isMutable: isMutable)
            var thrown = 0
            let result = __kk_kproperty0_get(stub, kProperty0TypeID, 0, &thrown)
            #expect(result == runtimeNullSentinelInt)
            let throwable = try requireThrownBox(thrown)
            #expect(throwable is RuntimeUnsupportedOperationExceptionBox)
            #expect(throwable.message == "call/callBy are not supported for this declaration.")
        }
    }

    @Test
    func kproperty0GetStillRejectsNonLocalStubs() throws {
        // Non-local stubs park `call` at the (interfaceSlot, 0) key `get`
        // resolves to, so __kk_kproperty0_get keeps rejecting them rather than
        // dispatching a mismatched-arity call.
        let stub = kk_kproperty_stub_create_cached_typed(
            runtimeString("value"),
            runtimeString("String"),
            runtimeString("nonlocal-\(UUID().uuidString)"),
            0,
            0,
            0
        )
        var thrown = 0
        _ = __kk_kproperty0_get(stub, kProperty0TypeID, 0, &thrown)
        #expect(try requireThrownBox(thrown) is RuntimeUnsupportedOperationExceptionBox)
    }

    @Test
    func callAndCallByThrowUnsupportedOperationException() throws {
        let stub = makeStub(isMutable: 0)
        let emptyArgs = registerRuntimeObject(RuntimeListBox(elements: []))
        var thrown = 0
        _ = __kk_kcallable_call(stub, emptyArgs, &thrown)
        #expect(try requireThrownBox(thrown) is RuntimeUnsupportedOperationExceptionBox)

        thrown = 0
        _ = __kk_kcallable_call_by(stub, 0, &thrown)
        #expect(try requireThrownBox(thrown) is RuntimeUnsupportedOperationExceptionBox)
    }

    @Test
    func getterAndSetterAccessorCallsThrowUnsupportedOperationException() throws {
        let stub = makeStub(isMutable: 1)
        // getter.call() takes no argument; setter.call(value) takes one —
        // matching arity reaches the unsupported-accessor body on the JVM too.
        for (member, argCount) in [(9, 0), (10, 1)] {
            let accessor = __kk_kcallable_get_metadata(stub, member)
            #expect(accessor != 0)
            #expect(accessor != runtimeNullSentinelInt)
            var thrown = runtimeAllocateThrowable(message: "stale")
            let args = registerRuntimeObject(RuntimeListBox(elements: Array(repeating: 0, count: argCount)))
            #expect(__kk_kcallable_call(accessor, args, &thrown) == runtimeNullSentinelInt)
            let callFailure = try requireThrownBox(thrown)
            #expect(callFailure is RuntimeUnsupportedOperationExceptionBox)
            #expect(callFailure.message == "call/callBy are not supported for this declaration.")
            #expect(__kk_kcallable_call(accessor, args, nil) == runtimeNullSentinelInt)

            thrown = runtimeAllocateThrowable(message: "stale")
            let invokeResult = argCount == 0
                ? kk_function_invoke_0(accessor, &thrown)
                : kk_function_invoke(accessor, 0, &thrown)
            #expect(invokeResult == runtimeNullSentinelInt)
            let invokeFailure = try requireThrownBox(thrown)
            #expect(invokeFailure is RuntimeUnsupportedOperationExceptionBox)
            #expect(invokeFailure.message == "call/callBy are not supported for this declaration.")
            #expect((argCount == 0 ? kk_function_invoke_0(accessor, nil) : kk_function_invoke(accessor, 0, nil))
                == runtimeNullSentinelInt)
        }
    }

    @Test
    func localStubsAreCachedPerIdentity() {
        let identity = "local-delegated-\(UUID().uuidString)"
        let nameRaw = runtimeString("value")
        let returnTypeRaw = runtimeString("String")
        let identityRaw = runtimeString(identity)
        let first = kk_kproperty_stub_create_local(nameRaw, returnTypeRaw, identityRaw, 0)
        let second = kk_kproperty_stub_create_local(nameRaw, returnTypeRaw, identityRaw, 0)
        #expect(first == second)
    }

    @Test
    func localStubDoesNotCollideWithMemberStubIdentity() {
        let identity = "shared-identity-\(UUID().uuidString)"
        let nameRaw = runtimeString("value")
        let returnTypeRaw = runtimeString("String")
        let identityRaw = runtimeString(identity)
        let member = kk_kproperty_stub_create_cached(nameRaw, returnTypeRaw, identityRaw)
        let local = kk_kproperty_stub_create_local(nameRaw, returnTypeRaw, identityRaw, 0)
        #expect(member != local)
        #expect(kk_op_is(local, nominalTypeToken(for: "kotlin.reflect.KProperty0")) == 1)
        #expect(kk_op_is(member, nominalTypeToken(for: "kotlin.reflect.KProperty0")) == 0)
    }

    @Test
    func toStringQualifiesBuiltinReturnTypeDescriptor() {
        // KUU-3896: a local delegated stub carries only the legacy `returnType`
        // descriptor (no KType handle), so `property.toString()` renders it
        // through the same builtin-name qualification `property.returnType`
        // uses — `val value: kotlin.Int`, matching kotlinc.
        let valStub = kk_kproperty_stub_create_local(
            runtimeString("value"),
            runtimeString("Int"),
            runtimeString("local-delegated-\(UUID().uuidString)"),
            0
        )
        #expect(runtimeRenderAnyForPrint(valStub) == "val value: kotlin.Int")

        let varStub = kk_kproperty_stub_create_local(
            runtimeString("count"),
            runtimeString("Int?"),
            runtimeString("local-delegated-\(UUID().uuidString)"),
            1
        )
        #expect(runtimeRenderAnyForPrint(varStub) == "var count: kotlin.Int?")
    }

    private func makeStub(isMutable: Int) -> Int {
        kk_kproperty_stub_create_local(
            runtimeString("value"),
            runtimeString("String"),
            runtimeString("local-delegated-\(UUID().uuidString)"),
            isMutable
        )
    }

}
