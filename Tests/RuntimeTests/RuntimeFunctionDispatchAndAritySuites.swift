@testable import Runtime
import RuntimeABI
import Testing

@Suite(.runtimeIsolation(.all))
struct RuntimeFunctionArityTests {
    private func functionToken(_ arity: Int, nullable: Bool = false, suspend: Bool = false) -> Int {
        let payload = Int64(arity) | (suspend ? 0x100 : 0)
        return Int((payload << RuntimeTypeTokenEncoding.payloadShift)
            | RuntimeTypeTokenEncoding.functionBase
            | (nullable ? RuntimeTypeTokenEncoding.nullableBit : 0))
    }

    @Test(arguments: [0, 1, 2, 6, 22])
    func rawFunctionsMatchOnlyRegisteredArity(arity: Int) {
        let raw = 0x123400
        #expect(kk_op_is(raw, functionToken(arity)) == 0)
        #expect(kk_function_value_tag_arity(raw, arity) == raw)
        #expect(kk_op_is(raw, functionToken(arity)) == 1)
        #expect(kk_op_is(raw, functionToken(arity + 1)) == 0)
        #expect(kk_op_is(raw, functionToken(arity, nullable: true)) == 1)
        #expect(kk_op_safe_cast(raw, functionToken(arity)) == raw)
        #expect(kk_op_safe_cast(raw, functionToken(arity + 1)) == runtimeNullSentinelInt)
        #expect(kk_op_is(runtimeNullSentinelInt, functionToken(arity)) == 0)
        #expect(kk_op_is(runtimeNullSentinelInt, functionToken(arity, nullable: true)) == 1)
    }

    @Test func suspendFunctionsMatchTheirSuspendTypeAndLoweredFunctionShape() {
        let suspendRaw = 0x123500
        let plainRaw = 0x123600
        _ = kk_function_value_tag_arity(suspendRaw, 0x100)
        _ = kk_function_value_tag_arity(plainRaw, 0)

        #expect(kk_op_is(suspendRaw, functionToken(0, suspend: true)) == 1)
        #expect(kk_op_is(suspendRaw, functionToken(0)) == 0)
        #expect(kk_op_is(suspendRaw, functionToken(1)) == 1)
        #expect(kk_op_is(plainRaw, functionToken(0, suspend: true)) == 0)
        #expect(kk_op_is(plainRaw, functionToken(0)) == 1)
        #expect(kk_op_safe_cast(suspendRaw, functionToken(0, suspend: true)) == suspendRaw)
        #expect(kk_op_safe_cast(plainRaw, functionToken(0, suspend: true)) == runtimeNullSentinelInt)
    }

    @Test func suspendCastAcceptsLoweredFunctionShape() {
        // KUU-3801: `x as suspend (P1..Pn) -> R` is a JVM checkcast of the
        // lowered `Function{n+1}` shape — a plain
        // `(P1..Pn, Continuation<R>) -> Any?` value passes, while `is`/`as?`
        // keep requiring the SuspendFunction marker.
        let erasedRaw = 0x123700      // (Continuation<Unit>) -> Any?, Function1
        let suspendRaw = 0x123800     // suspend () -> Unit
        let wrongArityRaw = 0x123900  // () -> Unit, Function0
        _ = kk_function_value_tag_arity(erasedRaw, 1)
        _ = kk_function_value_tag_arity(suspendRaw, 0x100)
        _ = kk_function_value_tag_arity(wrongArityRaw, 0)

        var thrown = 0
        #expect(kk_op_cast(erasedRaw, functionToken(0, suspend: true), &thrown) == erasedRaw)
        #expect(thrown == 0)
        #expect(kk_op_cast(suspendRaw, functionToken(0, suspend: true), &thrown) == suspendRaw)
        #expect(thrown == 0)
        _ = kk_op_cast(wrongArityRaw, functionToken(0, suspend: true), &thrown)
        #expect(thrown != 0)
        thrown = 0

        // The boxed Function1 path answers the same lowered-shape check.
        let boxed = kk_function_create_1(0x456700, 0, nil)
        #expect(kk_op_cast(boxed, functionToken(0, suspend: true), &thrown) == boxed)
        #expect(thrown == 0)

        // A true suspend lambda still passes, at its declared arity only.
        let suspended = kk_suspend_function_create(0x234500, 0, 0, 0x345600)
        #expect(kk_op_cast(suspended, functionToken(0, suspend: true), &thrown) == suspended)
        #expect(thrown == 0)
        _ = kk_op_cast(suspended, functionToken(1, suspend: true), &thrown)
        #expect(thrown != 0)
        thrown = 0

        // `is`/`as?` keep the marker check: the erased Function1 shape is
        // not a SuspendFunction0.
        #expect(kk_op_is(erasedRaw, functionToken(0, suspend: true)) == 0)
        #expect(kk_op_safe_cast(erasedRaw, functionToken(0, suspend: true)) == runtimeNullSentinelInt)

        // Arity scales: (P, Continuation<R>) -> Any? as suspend (P) -> R.
        let erasedUnaryRaw = 0x124000  // Function2
        _ = kk_function_value_tag_arity(erasedUnaryRaw, 2)
        #expect(kk_op_cast(erasedUnaryRaw, functionToken(1, suspend: true), &thrown) == erasedUnaryRaw)
        #expect(thrown == 0)
        _ = kk_op_cast(erasedUnaryRaw, functionToken(0, suspend: true), &thrown)
        #expect(thrown != 0)
    }

    @Test func taggedCallableReferencesMatchFunctionArity() {
        let function = kk_callable_ref_tag_kfunction(0x234500, 0, 0, 2, 0)
        #expect(kk_op_is(function, functionToken(2)) == 1)
        #expect(kk_op_is(function, functionToken(1)) == 0)
        let property = kk_callable_ref_tag_kproperty(0x345600, 0, 0, 0)
        #expect(kk_op_is(property, functionToken(0)) == 0)

        let suspendFunction = kk_callable_ref_tag_kfunction(0x456700, 0, 0, 1, 1)
        #expect(kk_op_is(suspendFunction, functionToken(1, suspend: true)) == 1)
        #expect(kk_op_is(suspendFunction, functionToken(1)) == 0)
        #expect(kk_op_is(suspendFunction, functionToken(2)) == 1)
    }

    @Test func callableReferenceMetadataSupportsNominalReflectionChecks() {
        func nominalToken(_ typeID: Int64) -> Int {
            Int((typeID << RuntimeTypeTokenEncoding.payloadShift) | RuntimeTypeTokenEncoding.nominalBase)
        }
        let function = kk_callable_ref_tag_kfunction(0x234500, 0, 0, 1, 0)
        let copied = kk_function_create_1(0x456700, 0, nil)
        __kk_function_copy_description(function, copied)
        for value in [function, copied] {
            #expect(kk_op_is(value, nominalToken(kFunctionRuntimeTypeID)) == 1)
            #expect(kk_op_is(value, nominalToken(kCallableRuntimeTypeID)) == 1)
            #expect(kk_op_safe_cast(value, nominalToken(kFunctionRuntimeTypeID)) == value)
            #expect(kk_op_is(value, nominalToken(kPropertyRuntimeTypeID)) == 0)
        }
        let lambda = kk_function_value_tag_arity(0x567800, 1)
        #expect(kk_op_is(lambda, nominalToken(kFunctionRuntimeTypeID)) == 0)
        #expect(kk_op_is(lambda, nominalToken(kCallableRuntimeTypeID)) == 0)
        #expect(kk_op_is(runtimeNullSentinelInt, nominalToken(kCallableRuntimeTypeID)) == 0)
    }

    @Test func taggingPreservesRawInvocationAndCastIdentity() {
        let entry: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { a, b, _ in a + b }
        let raw = unsafeBitCast(entry, to: Int.self)
        let tagged = kk_function_value_tag_arity(raw, 2)
        var thrown = 0
        let cast = kk_op_cast(tagged, functionToken(2), &thrown)
        #expect(thrown == 0)
        #expect(cast == raw)
        #expect(kk_function_invoke_2(cast, 1, 2, &thrown) == 3)
        #expect(thrown == 0)
        _ = kk_op_cast(tagged, functionToken(1), &thrown)
        #expect(thrown != 0)
    }

    @Test func boxedFunctionsStillMatchTheirArity() {
        let boxed = kk_function_create_1(0x456700, 0, nil)
        #expect(kk_op_is(boxed, functionToken(1)) == 1)
        #expect(kk_op_is(boxed, functionToken(2)) == 0)
        let reflected = __kk_kfunction_create(0, 2, 0, 0, 0x567800, 0)
        #expect(kk_op_is(reflected, functionToken(2)) == 1)
        #expect(kk_op_is(reflected, functionToken(1)) == 0)
        #expect(kk_op_is(42, functionToken(1)) == 0)
    }

    @Test func boxedSuspendFunctionChecksRequireTheSuspendMarkerAndMatchingArity() {
        let regular = kk_function_create_0(0x123400, 0, nil)
        let suspended = kk_suspend_function_create(0x234500, 0, 0, 0x345600)

        #expect(kk_op_is(regular, functionToken(0)) == 1)
        #expect(kk_op_is(regular, functionToken(0, suspend: true)) == 0)
        #expect(kk_op_is(suspended, functionToken(0)) == 0)
        #expect(kk_op_is(suspended, functionToken(0, suspend: true)) == 1)
        #expect(kk_op_is(suspended, functionToken(1, suspend: true)) == 0)
    }

    @Test func suspendFunctionChecksAcceptNominalImplementations() {
        let customTypeID = runtimeStableNominalTypeID(fqName: "test.CustomSuspendFunction")
        let suspendFunction0ID = runtimeStableNominalTypeID(fqName: "kotlin.coroutines.SuspendFunction0")
        runtimeRegisterTypeEdge(childTypeID: customTypeID, parentTypeID: suspendFunction0ID)
        let value = kk_object_new(0, Int(customTypeID))

        #expect(kk_op_is(value, functionToken(0, suspend: true)) == 1)
        #expect(kk_op_is(value, functionToken(1, suspend: true)) == 0)
        #expect(kk_op_is(value, functionToken(0)) == 0)
    }

    @Test func samCallableAdaptersRespectNominalFunctionSupertypes() {
        let actionID = runtimeStableNominalTypeID(fqName: "test.Action")
        let actionWrapperID = runtimeStableNominalTypeID(fqName: "test.ActionWrapper")
        let functionActionID = runtimeStableNominalTypeID(fqName: "test.FunctionAction")
        let functionWrapperID = runtimeStableNominalTypeID(fqName: "test.FunctionActionWrapper")
        let suspendedID = runtimeStableNominalTypeID(fqName: "test.SuspendedAction")
        let suspendedWrapperID = runtimeStableNominalTypeID(fqName: "test.SuspendedActionWrapper")
        let suspendFunctionID = runtimeStableNominalTypeID(fqName: "test.SuspendFunctionAction")
        let suspendWrapperID = runtimeStableNominalTypeID(fqName: "test.SuspendFunctionActionWrapper")
        let function0ID = runtimeStableNominalTypeID(fqName: "kotlin.Function.Function0")
        let suspendFunction0ID = runtimeStableNominalTypeID(fqName: "kotlin.coroutines.SuspendFunction0")

        runtimeRegisterTypeEdge(childTypeID: actionWrapperID, parentTypeID: actionID)
        runtimeRegisterTypeEdge(childTypeID: functionWrapperID, parentTypeID: functionActionID)
        runtimeRegisterTypeEdge(childTypeID: functionActionID, parentTypeID: function0ID)
        runtimeRegisterTypeEdge(childTypeID: suspendedWrapperID, parentTypeID: suspendedID)
        runtimeRegisterTypeEdge(childTypeID: suspendWrapperID, parentTypeID: suspendFunctionID)
        runtimeRegisterTypeEdge(childTypeID: suspendFunctionID, parentTypeID: suspendFunction0ID)

        let action = kk_object_new(2, Int(actionWrapperID))
        let functionAction = kk_object_new(2, Int(functionWrapperID))
        let suspended = kk_object_new(2, Int(suspendedWrapperID))
        let suspendFunctionAction = kk_object_new(2, Int(suspendWrapperID))
        __kk_sam_adapter_set_identity(action, Int(actionID), 0x123400, runtimeNullSentinelInt, 0, 0)
        __kk_sam_adapter_set_identity(functionAction, Int(functionActionID), 0x123400, runtimeNullSentinelInt, 0, 0)
        __kk_sam_adapter_set_identity(suspended, Int(suspendedID), 0x123400, runtimeNullSentinelInt, 0, 1)
        __kk_sam_adapter_set_identity(suspendFunctionAction, Int(suspendFunctionID), 0x123400, runtimeNullSentinelInt, 0, 1)
        // A stale function tag must not override the SAM's nominal identity.
        _ = kk_function_value_tag_arity(action, 0)

        #expect(kk_op_is(action, functionToken(0)) == 0)
        #expect(kk_op_is(functionAction, functionToken(0)) == 1)
        #expect(kk_op_is(functionAction, functionToken(1)) == 0)
        #expect(kk_op_is(suspended, functionToken(1)) == 0)
        #expect(kk_op_is(suspendFunctionAction, functionToken(1)) == 1)
        #expect(kk_op_is(suspendFunctionAction, functionToken(0, suspend: true)) == 1)

        // A plain nominal object (no SAM identity) whose interface inherits
        // `suspend () -> T` is also a Function1, like on the JVM.
        let plainSuspendFunctionAction = kk_object_new(2, Int(suspendWrapperID))
        #expect(kk_op_is(plainSuspendFunctionAction, functionToken(1)) == 1)
        #expect(kk_op_is(plainSuspendFunctionAction, functionToken(0, suspend: true)) == 1)
        #expect(kk_op_is(plainSuspendFunctionAction, functionToken(0)) == 0)
        #expect(kk_op_is(plainSuspendFunctionAction, functionToken(2)) == 0)

        let function = kk_function_create_0(0x123400, 0, nil)
        __kk_callable_adapter_set_identity(function, 0, 0x123400, runtimeNullSentinelInt, 0, 0, 0)
        #expect(kk_op_is(function, functionToken(0)) == 1)
        #expect(kk_op_is(function, functionToken(1)) == 0)
    }
}

private func callablePayload(_ receiver: Int) -> Int {
    kk_array_get_inbounds(receiver, 0)
}

private let callable0: KKClosureThunkEntryPoint = { receiver, thrown in
    thrown?.pointee = 0
    return kk_box_int(callablePayload(receiver))
}
private let callable1: KKClosureFunctionEntryPoint1 = { receiver, value, thrown in
    thrown?.pointee = 0
    return kk_box_int(callablePayload(receiver) + kk_unbox_int(value))
}
private let callable2: KKClosureFunctionEntryPoint2 = { receiver, a, b, thrown in
    thrown?.pointee = 0
    return kk_box_int(callablePayload(receiver) + kk_unbox_int(a) + kk_unbox_int(b))
}
private let callable3: KKClosureFunctionEntryPoint3 = { receiver, a, b, c, thrown in
    thrown?.pointee = 0
    return kk_box_int(callablePayload(receiver) + kk_unbox_int(a) + kk_unbox_int(b) + kk_unbox_int(c))
}
private let callable4: KKClosureFunctionEntryPoint4 = { receiver, a, b, c, d, thrown in
    thrown?.pointee = 0
    return kk_box_int(callablePayload(receiver) + kk_unbox_int(a) + kk_unbox_int(b) + kk_unbox_int(c) + kk_unbox_int(d))
}
private let callable5: KKClosureFunctionEntryPoint5 = { receiver, a, b, c, d, e, thrown in
    thrown?.pointee = 0
    return kk_box_int(callablePayload(receiver) + kk_unbox_int(a) + kk_unbox_int(b) + kk_unbox_int(c) + kk_unbox_int(d) + kk_unbox_int(e))
}
private let callable6: KKClosureFunctionEntryPoint6 = { receiver, a, b, c, d, e, f, thrown in
    thrown?.pointee = 0
    return kk_box_int(callablePayload(receiver) + kk_unbox_int(a) + kk_unbox_int(b) + kk_unbox_int(c) + kk_unbox_int(d) + kk_unbox_int(e) + kk_unbox_int(f))
}
private let rawSum7: KKFunctionEntryPoint7 = { a, b, c, d, e, f, g, thrown in
    thrown?.pointee = 0
    return a + b + c + d + e + f + g
}
private let callable14: KKClosureFunctionEntryPoint14 = { receiver, a, b, c, d, e, f, g, h, i, j, k, l, m, n, thrown in
    thrown?.pointee = 0
    let arguments = [a, b, c, d, e, f, g, h, i, j, k, l, m, n]
    return kk_box_int(callablePayload(receiver) + arguments.reduce(0) { $0 + kk_unbox_int($1) })
}
private let callableIdentity: KKClosureFunctionEntryPoint1 = { _, value, thrown in
    thrown?.pointee = 0
    return value
}
private let callableThrow: KKClosureFunctionEntryPoint1 = { receiver, _, thrown in
    thrown?.pointee = callablePayload(receiver)
    return 0
}
private let rawIncrement: KKFunctionEntryPoint1 = { value, thrown in
    thrown?.pointee = 0
    return value + 1
}
private let capturedIncrement: KKClosureFunctionEntryPoint1 = { capture, value, thrown in
    thrown?.pointee = 0
    return capture + value
}

private func makeCallable(_ arity: Int, fnPtr: Int? = nil, payload: Int = 10) -> Int {
    let methods = [
        unsafeBitCast(callable0, to: Int.self), unsafeBitCast(callable1, to: Int.self),
        unsafeBitCast(callable2, to: Int.self), unsafeBitCast(callable3, to: Int.self),
        unsafeBitCast(callable4, to: Int.self), unsafeBitCast(callable5, to: Int.self),
        unsafeBitCast(callable6, to: Int.self),
    ]
    let object = kk_object_new(1, 0)
    var thrown = 0
    _ = kk_array_set(object, 0, payload, &thrown)
    let typeID = runtimeStableNominalTypeID(fqName: "kotlin.Function.Function\(arity)")
    _ = kk_object_register_itable_iface(object, Int(typeID), 3)
    _ = kk_object_register_itable_method(object, 3, 0, fnPtr ?? methods[arity])
    return object
}

private func makeCallableSupportingArities(_ arities: [Int], payload: Int = 10) -> Int {
    let methods = [
        unsafeBitCast(callable0, to: Int.self), unsafeBitCast(callable1, to: Int.self),
        unsafeBitCast(callable2, to: Int.self), unsafeBitCast(callable3, to: Int.self),
        unsafeBitCast(callable4, to: Int.self), unsafeBitCast(callable5, to: Int.self),
        unsafeBitCast(callable6, to: Int.self),
    ]
    let object = kk_object_new(1, 0)
    var thrown = 0
    _ = kk_array_set(object, 0, payload, &thrown)
    for (index, arity) in arities.enumerated() {
        let slot = 3 + index
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.Function.Function\(arity)")
        _ = kk_object_register_itable_iface(object, Int(typeID), slot)
        _ = kk_object_register_itable_method(object, slot, 0, methods[arity])
    }
    return object
}

private func invoke(_ arity: Int, _ function: Int, _ thrown: UnsafeMutablePointer<Int>) -> Int {
    switch arity {
    case 0: return kk_function_invoke_0(function, thrown)
    case 1: return kk_function_invoke(function, kk_box_int(1), thrown)
    case 2: return kk_function_invoke_2(function, kk_box_int(1), kk_box_int(2), thrown)
    case 3: return kk_function_invoke_3(function, kk_box_int(1), kk_box_int(2), kk_box_int(3), thrown)
    case 4: return kk_function_invoke_4(function, kk_box_int(1), kk_box_int(2), kk_box_int(3), kk_box_int(4), thrown)
    case 5: return kk_function_invoke_5(function, kk_box_int(1), kk_box_int(2), kk_box_int(3), kk_box_int(4), kk_box_int(5), thrown)
    default: return kk_function_invoke_6(function, kk_box_int(1), kk_box_int(2), kk_box_int(3), kk_box_int(4), kk_box_int(5), kk_box_int(6), thrown)
    }
}

private func wrap(_ arity: Int, _ function: Int, _ thrown: UnsafeMutablePointer<Int>) -> Int {
    switch arity {
    case 0: return kk_function_create_0(function, 0, thrown)
    case 1: return kk_function_create_1(function, 0, thrown)
    case 2: return kk_function_create_2(function, 0, thrown)
    case 3: return kk_function_create_3(function, 0, thrown)
    case 4: return kk_function_create_4(function, 0, thrown)
    case 5: return kk_function_create_5(function, 0, thrown)
    default: return kk_function_create_6(function, 0, thrown)
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeFunctionObjectDispatchTests {
    @Test
    func dispatchTableRegistrationPreservesOtherObjectsAndSlots() {
        let first = kk_object_new(0, 0)
        let second = kk_object_new(0, 0)
        let a = unsafeBitCast(callable0, to: Int.self)
        let b = unsafeBitCast(rawIncrement, to: Int.self)
        let iface1 = Int(runtimeStableNominalTypeID(fqName: "test.DispatchOne"))
        let iface2 = Int(runtimeStableNominalTypeID(fqName: "test.DispatchTwo"))
        for object in [first, second] {
            #expect(kk_object_register_itable_iface(object, iface1, 1) == 0)
            #expect(kk_object_register_itable_iface(object, iface2, 2) == 0)
            #expect(kk_object_register_itable_method(object, 1, 0, a) == 0)
            #expect(kk_object_register_itable_method(object, 2, 0, b) == 0)
            #expect(kk_object_register_vtable_method(object, 0, a) == 0)
            #expect(kk_object_register_vtable_method(object, 1, b) == 0)
        }
        _ = kk_object_register_itable_iface(first, iface1, 3)
        _ = kk_object_register_itable_method(first, 3, 0, b)
        _ = kk_object_register_itable_method(first, 2, 0, a)
        _ = kk_object_register_vtable_method(first, 0, b)
        _ = kk_object_register_itable_iface(first, iface2, -1)
        _ = kk_object_register_itable_method(first, 2, 0, 0)
        _ = kk_object_register_vtable_method(first, 1, 0)
        #expect(kk_itable_lookup_dynamic(first, iface1, 0) == b && kk_itable_lookup_dynamic(first, iface2, 0) == a)
        #expect(kk_itable_lookup(first, 1, 0) == a)
        #expect(kk_itable_lookup_dynamic(second, iface1, 0) == a && kk_itable_lookup_dynamic(second, iface2, 0) == b)
        #expect(kk_vtable_lookup(first, 0) == b && kk_vtable_lookup(first, 1) == b)
        #expect(kk_vtable_lookup(second, 0) == a && kk_vtable_lookup(second, 1) == b)
    }

    @Test(arguments: 0...6)
    func dispatchesObjectAndKeepsBoxingIdempotent(arity: Int) {
        let object = makeCallable(arity)
        var thrown = 0
        #expect(kk_unbox_int(invoke(arity, object, &thrown)) == 10 + arity * (arity + 1) / 2)
        #expect(thrown == 0)
        #expect(wrap(arity, object, &thrown) == object)
        #expect(kk_function_value_closure_raw(object) == object)
        #expect(kk_function_value_fn_ptr(object) != object)
        #expect(thrown == 0)
    }

    @Test func extractsBothValuesFromCapturedRawAndCallableFunctions() {
        let raw = unsafeBitCast(rawIncrement, to: Int.self)
        var thrown = 0
        let captured = kk_function_create_1(unsafeBitCast(capturedIncrement, to: Int.self), 17, &thrown)
        let object = makeCallable(1)
        #expect(thrown == 0)
        for (function, expected) in [(raw, 0), (captured, 17), (object, object)] {
            var environment = -1
            let pointer = kk_function_value_pair(function, &environment)
            #expect(pointer == kk_function_value_fn_ptr(function))
            #expect(environment == kk_function_value_closure_raw(function))
            #expect(kk_function_value_pair(function, nil) == pointer)
            #expect(environment == expected)
        }
    }

    @Test func dispatchesMultiArityFunctionObjectsByRequestedArity() {
        let object = makeCallableSupportingArities([0, 1])
        var thrown = 0
        #expect(kk_unbox_int(kk_function_invoke_0(object, &thrown)) == 10)
        #expect(thrown == 0)

        #expect(kk_unbox_int(kk_function_invoke(object, kk_box_int(1), &thrown)) == 11)
        #expect(thrown == 0)
    }

    @Test func retainsRawAndCapturedFunctionABIs() {
        var thrown = 0
        #expect(kk_function_invoke(unsafeBitCast(rawIncrement, to: Int.self), 3, &thrown) == 4)
        let function = kk_function_create_1(unsafeBitCast(capturedIncrement, to: Int.self), 10, &thrown)
        #expect(kk_function_invoke(function, 3, &thrown) == 13)
        #expect(kk_function_create_1(function, 0, &thrown) == function)
        #expect(thrown == 0)
    }

    @Test(arguments: [false, true])
    func invocationDescriptorsMatchTheExportedSignatures(suspended: Bool) throws {
        let base = suspended ? "kk_suspend_function_invoke" : "kk_function_invoke"
        let maximum = suspended ? 6 : 22
        for arity in 0 ... maximum {
            let name = arity == 1 ? base : "\(base)_\(arity)"
            let descriptor = try #require(RuntimeFunctionInvocation.lookup(arity: arity, isSuspend: suspended))
            #expect(descriptor.arity == arity)
            #expect(descriptor.spec == RuntimeABISpec.byName[name])
            #expect(descriptor.spec == RuntimeFunctionInvocation.byName[name]?.spec)
            #expect(descriptor.spec.isThrowing)
            #expect(descriptor.supportsWasm == (!suspended && arity <= 6))
            var parameters = ["functionRaw"]
            parameters += (0 ..< arity).map { arity == 1 ? "arg" : "arg\($0 + 1)" }
            if suspended { parameters.append("continuation") }
            parameters.append("outThrown")
            #expect(descriptor.spec.parameters.map(\.name) == parameters)
            let factory = arity <= 6 ? "kk_function_create_\(arity)" : "kk_function_create_high_arity"
            #expect(descriptor.factory == RuntimeABISpec.byName[factory])
        }
        #expect(RuntimeFunctionInvocation.lookup(arity: -1, isSuspend: suspended) == nil)
        #expect(RuntimeFunctionInvocation.lookup(arity: maximum + 1, isSuspend: suspended) == nil)
        #expect(RuntimeFunctionInvocation.byName[base + "_1"] == nil)
        #expect(RuntimeFunctionInvocation.byName["invoke"] == nil)
    }

    @Test
    func capturesHighArityEnvironmentsAndRejectsUnsupportedWidths() {
        let sum: KKClosureFunctionEntryPoint7 = { capture, a, b, c, d, e, f, g, thrown in
            thrown?.pointee = 0
            return capture + a + b + c + d + e + f + g
        }
        let pointer = unsafeBitCast(sum, to: Int.self)
        var thrown = 0
        let function = kk_function_create_high_arity(pointer, 8, 7, &thrown)
        #expect(thrown == 0)
        #expect(kk_function_invoke_7(function, 1, 2, 3, 4, 5, 6, 7, &thrown) == 36)
        #expect(thrown == 0)
        #expect(kk_function_create_high_arity(function, 0, 7, &thrown) == function)
        #expect(thrown == 0)
        for arity in [6, 23] {
            thrown = 0
            #expect(kk_function_create_high_arity(pointer, 0, arity, &thrown) == 0)
            #expect(thrown != 0)
        }
    }

    @Test
    func dispatchesHighArityRawAndObjectFunctions() {
        var thrown = 0
        let raw = unsafeBitCast(rawSum7, to: Int.self)
        #expect(kk_function_invoke_7(raw, 1, 2, 3, 4, 5, 6, 7, &thrown) == 28)
        #expect(thrown == 0)

        let object = makeCallable(14, fnPtr: unsafeBitCast(callable14, to: Int.self))
        let result = kk_function_invoke_14(
            object,
            kk_box_int(1), kk_box_int(2), kk_box_int(3), kk_box_int(4), kk_box_int(5),
            kk_box_int(6), kk_box_int(7), kk_box_int(8), kk_box_int(9), kk_box_int(10),
            kk_box_int(11), kk_box_int(12), kk_box_int(13), kk_box_int(14),
            &thrown
        )
        #expect(kk_unbox_int(result) == 115)
        #expect(thrown == 0)
    }

    @Test(arguments: 0...4)
    func dispatchesNativeCallbackPairs(arity: Int) {
        let object = makeCallable(arity)
        for pair in [(fnPtr: object, closureRaw: 0), resolveFunctionValuePair(fnPtr: object, closureRaw: 0)] {
            var thrown = 0
            let result: Int
            switch arity {
            case 0:
                result = runtimeInvokeClosureThunk(fnPtr: pair.fnPtr, closureRaw: pair.closureRaw, outThrown: &thrown)
            case 1:
                result = runtimeInvokeCollectionLambda1(fnPtr: pair.fnPtr, closureRaw: pair.closureRaw, value: kk_box_int(1), outThrown: &thrown)
            case 2:
                result = runtimeInvokeCollectionLambda2(fnPtr: pair.fnPtr, closureRaw: pair.closureRaw, lhs: kk_box_int(1), rhs: kk_box_int(2), outThrown: &thrown)
            case 3:
                result = runtimeInvokeCollectionLambda3(fnPtr: pair.fnPtr, closureRaw: pair.closureRaw, arg1: kk_box_int(1), arg2: kk_box_int(2), arg3: kk_box_int(3), outThrown: &thrown)
            default:
                result = runtimeInvokeCollectionLambda4(fnPtr: pair.fnPtr, closureRaw: pair.closureRaw, arg1: kk_box_int(1), arg2: kk_box_int(2), arg3: kk_box_int(3), arg4: kk_box_int(4), outThrown: &thrown)
            }
            #expect(kk_unbox_int(result) == 10 + arity * (arity + 1) / 2)
            #expect(thrown == 0)
        }
    }

    @Test func dispatchesResultCallbacks() {
        let supplier = makeCallable(0)
        let transform = makeCallable(1, fnPtr: unsafeBitCast(callableIdentity, to: Int.self))
        var thrown = 0
        let result = runtimeResultRunCatching(supplier, 0, &thrown)
        let value = runtimeResultValueOrNull(result)
        #expect(kk_unbox_int(value) == 10)
        let mapped = runtimeResultMap(result, transform, 0, &thrown)
        #expect(runtimeResultValueOrNull(mapped) == value)
        let pair = resolveFunctionValuePair(fnPtr: transform, closureRaw: 0)
        let mappedPair = runtimeResultMap(result, pair.fnPtr, pair.closureRaw, &thrown)
        #expect(runtimeResultValueOrNull(mappedPair) == value)
        #expect(thrown == 0)
        let invalid = runtimeResultRunCatching(kk_object_new(1, 0), 0, &thrown)
        #expect(runtimeResultIsFailure(invalid))
        #expect(thrown == 0)
    }

    @Test func preservesErasedArgumentsInNativeCallbacksAndSplitPairs() {
        let object = makeCallable(1, fnPtr: unsafeBitCast(callableIdentity, to: Int.self))
        let boxed = kk_box_int(123)
        var thrown = 0
        #expect(runtimeInvokeCollectionLambda1MaybeWrapped(fnPtr: object, closureRaw: 0, value: boxed, outThrown: &thrown) == boxed)
        #expect(runtimeInvokeCollectionLambda1(fnPtr: kk_function_value_fn_ptr(object), closureRaw: kk_function_value_closure_raw(object), value: boxed, outThrown: &thrown) == boxed)
        let pair = resolveFunctionValuePair(fnPtr: object, closureRaw: 0)
        #expect(runtimeInvokeCollectionLambda1PreservingBox(fnPtr: pair.fnPtr, closureRaw: pair.closureRaw, value: boxed, outThrown: &thrown) == boxed)
        #expect(thrown == 0)
    }

    @Test func propagatesExceptionsAndRejectsNoncallableObjectsAndWrongArity() {
        let error = runtimeAllocateThrowable(message: "getter failed")
        let object = makeCallable(1, fnPtr: unsafeBitCast(callableThrow, to: Int.self), payload: error)
        var thrown = 0
        #expect(kk_function_invoke(object, 0, &thrown) == 0)
        #expect(thrown == error)
        thrown = 0
        #expect(runtimeInvokeCollectionLambda1(fnPtr: object, closureRaw: 0, value: 0, outThrown: &thrown) == 0)
        #expect(thrown == error)
        for invalid in [kk_object_new(1, 0), registerRuntimeObject(RuntimeListBox(elements: [])), 0, runtimeNullSentinelInt] {
            thrown = 0
            #expect(kk_function_invoke(invalid, 0, &thrown) == 0)
            #expect(thrown != 0)
        }
        thrown = 0
        #expect(kk_function_invoke_0(object, &thrown) == 0)
        #expect(thrown != 0)
        thrown = 0
        #expect(kk_function_create_2(object, 0, &thrown) == 0)
        #expect(thrown != 0)
    }
}
