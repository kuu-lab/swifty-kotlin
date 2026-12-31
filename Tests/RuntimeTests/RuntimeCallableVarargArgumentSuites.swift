@testable import Runtime
import Testing

private func callableVarargObservationBridge(
    _ environment: Int, _ arguments: Int, _ mask: Int, _ thrown: UnsafeMutablePointer<Int>?
) -> Int {
    thrown?.pointee = 0
    if let counter = runtimeArrayBox(from: environment) { counter[0] += 1 }
    return registerRuntimeObject(RuntimeListBox(elements: [
        kk_list_get(arguments, 0, nil), kk_box_int(mask),
    ]))
}

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeCallableOmittedVarargTests {
    private func list(_ values: [Int]) -> Int {
        registerRuntimeObject(RuntimeListBox(elements: values))
    }

    private func callable(typeName: String, flags: Int, component: Int? = nil, environment: Int = 0) -> (Int, Int) {
        let typeID = runtimeStableNominalTypeID(fqName: typeName)
        let token = Int(RuntimeTypeTokenEncoding.nominalBase
            | ((typeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift))
        let parameter = __kk_kparameter_create_typed(
            0, runtimeMakeStringRaw("values"), runtimeMakeStringRaw(typeName), flags, 2, token
        )
        if typeName == "kotlin.Array" {
            _ = __kk_kparameter_set_array_component(parameter, component ?? __kk_array_component_type(1, 0))
        }
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 1))
        let tagged = kk_callable_ref_tag_kfunction(raw, runtimeMakeStringRaw("observe"), runtimeMakeStringRaw("kotlin.Any"), 1, 0)
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableVarargObservationBridge
        _ = __kk_kcallable_register(tagged, unsafeBitCast(bridge, to: Int.self), environment,
                                    list([parameter]), list([]), 1, 0, 0, list([]))
        return (tagged, parameter)
    }

    @Test func omittedVarargHasEmptyCorrectlyTypedArrayAndNoDefaultMask() throws {
        for name in [
            "Array", "BooleanArray", "ByteArray", "CharArray", "DoubleArray",
            "FloatArray", "IntArray", "LongArray", "ShortArray", "UByteArray",
            "UShortArray", "UIntArray", "ULongArray",
        ] {
            let typeName = "kotlin.\(name)"
            let (raw, _) = callable(typeName: typeName, flags: 2)
            let map = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
            var thrown = 0
            let result = __kk_kcallable_call_by(raw, map, &thrown)
            #expect(thrown == 0)
            let observed = try #require(runtimeReflectionObject(from: result, as: RuntimeListBox.self))
            #expect(observed.elements.count == 2)
            let array = try #require(runtimeArrayBox(from: observed.elements[0]))
            #expect(array.elements.isEmpty)
            let nominalTypeID = runtimeStableNominalTypeID(fqName: typeName)
            let expectedTypeIDs: Set<Int64> = runtimeCloneableArrayTypeIDs.contains(nominalTypeID)
                ? [nominalTypeID, runtimeCloneableNominalTypeID]
                : [nominalTypeID]
            #expect(runtimeArrayTypeIDs(rawValue: observed.elements[0]) == expectedTypeIDs)
            #expect(kk_unbox_int(observed.elements[1]) == 0)
        }
    }

    @Test func optionalVarargUsesDefaultMaskAndExplicitArraysKeepIdentity() throws {
        let (optional, _) = callable(typeName: "kotlin.IntArray", flags: 3)
        let emptyMap = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        var thrown = 0
        let optionalResult = __kk_kcallable_call_by(optional, emptyMap, &thrown)
        #expect(thrown == 0)
        let omitted = try #require(runtimeReflectionObject(from: optionalResult, as: RuntimeListBox.self))
        #expect(omitted.elements[0] == 0)
        #expect(kk_unbox_int(omitted.elements[1]) == 1)

        let (required, parameter) = callable(typeName: "kotlin.IntArray", flags: 2)
        let array = kk_array_new(0)
        runtimeRegisterArrayType(rawValue: array, typeID: runtimeStableNominalTypeID(fqName: "kotlin.IntArray"))
        let provided = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [array]))
        let explicitResult = __kk_kcallable_call_by(required, provided, &thrown)
        #expect(thrown == 0)
        let explicit = try #require(runtimeReflectionObject(from: explicitResult, as: RuntimeListBox.self))
        #expect(explicit.elements[0] == array)
        #expect(kk_unbox_int(explicit.elements[1]) == 0)

        let wrong = kk_array_new(0)
        runtimeRegisterArrayType(rawValue: wrong, typeID: runtimeStableNominalTypeID(fqName: "kotlin.Array"))
        let wrongMap = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [wrong]))
        #expect(__kk_kcallable_call_by(required, wrongMap, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
    }
    @Test func referenceEmptyComponentIsCheckedBeforeCallingAndIdentitySurvives() throws {
        let string = __kk_array_component_type(2, 0)
        let integer = __kk_array_component_type(3, 0)
        let counter = kk_array_new(1)
        let (raw, parameter) = callable(typeName: "kotlin.Array", flags: 2, component: string, environment: counter)
        let emptyMap = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        var thrown = 0
        let omittedResult = __kk_kcallable_call_by(raw, emptyMap, &thrown)
        #expect(thrown == 0)
        let omitted = try #require(runtimeReflectionObject(from: omittedResult, as: RuntimeListBox.self))
        #expect(runtimeArrayBox(from: omitted.elements[0])?.componentType == string)
        let valid = kk_array_new(0)
        runtimeRegisterArrayType(rawValue: valid, typeID: runtimeStableNominalTypeID(fqName: "kotlin.Array"))
        _ = __kk_array_tag_component(valid, string)
        let validMap = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [valid]))
        let result = __kk_kcallable_call_by(raw, validMap, &thrown)
        #expect(thrown == 0)
        #expect(runtimeReflectionObject(from: result, as: RuntimeListBox.self)?.elements[0] == valid)
        let counterBox = try #require(runtimeArrayBox(from: counter))
        let calls = counterBox[0]
        for component in [integer, 0] {
            let wrong = kk_array_new(0)
            runtimeRegisterArrayType(rawValue: wrong, typeID: runtimeStableNominalTypeID(fqName: "kotlin.Array"))
            if component != 0 { _ = __kk_array_tag_component(wrong, component) }
            let map = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [wrong]))
            #expect(__kk_kcallable_call_by(raw, map, &thrown) == runtimeNullSentinelInt)
            #expect(thrown != 0)
            #expect(runtimeArrayBox(from: counter)?[0] == calls)
        }
    }

    @Test func componentCopyAndRetaggingKeepTheAllocationClassifier() throws {
        let string = __kk_array_component_type(2, 0)
        let any = __kk_array_component_type(1, 0)
        let raw = kk_array_new(0)
        _ = __kk_array_tag_component(raw, string)
        _ = __kk_array_tag_component(raw, any)
        #expect(runtimeArrayBox(from: raw)?.componentType == string)
        let copied = __kk_array_copyOf(raw)
        #expect(copied != raw && runtimeArrayBox(from: copied)?.componentType == string)
        let resized = __kk_array_new_same_component(raw, 2)
        #expect(runtimeArrayBox(from: resized)?.componentType == string)
        #expect(runtimeArrayBox(from: resized)?.elements == [runtimeNullSentinelInt, runtimeNullSentinelInt])
    }

    @Test func componentErasureIsNullableIndependentAndSupportsBoundsAndNestedArrays() {
        let nullableString = __kk_array_component_type(2 | Int(RuntimeTypeTokenEncoding.nullableBit), 0)
        let string = __kk_array_component_type(2, 0)
        let integer = __kk_array_component_type(3, 0)
        let any = __kk_array_component_type(1, 0)
        #expect(nullableString == string)
        func nominal(_ name: String) -> Int {
            Int(RuntimeTypeTokenEncoding.nominalBase | (runtimeStableNominalTypeID(fqName: name) << RuntimeTypeTokenEncoding.payloadShift))
        }
        let characterSequence = __kk_array_component_type(nominal("kotlin.CharSequence"), 0)
        #expect(runtimeArrayComponentIsAssignable(string, to: characterSequence))
        #expect(!runtimeArrayComponentIsAssignable(integer, to: characterSequence))
        #expect(runtimeArrayComponentIsAssignable(integer, to: any))
        let arraysOfString = __kk_array_component_type(nominal("kotlin.Array"), string)
        let arraysOfInt = __kk_array_component_type(nominal("kotlin.Array"), integer)
        let arraysOfAny = __kk_array_component_type(nominal("kotlin.Array"), any)
        #expect(runtimeArrayComponentIsAssignable(arraysOfString, to: arraysOfAny))
        #expect(!runtimeArrayComponentIsAssignable(arraysOfInt, to: arraysOfString))
        #expect(__kk_array_component_type(nominal("kotlin.Array"), 0) == 0, "An erased nested array cannot prove a component")
    }

    @Test(arguments: [false, true])
    func unknownDeclarationComponentRejectsOmittedAndExplicitArraysBeforeInvocation(explicit: Bool) throws {
        let counter = kk_array_new(1)
        let (raw, parameter) = callable(typeName: "kotlin.Array", flags: 2, component: 0, environment: counter)
        #expect(runtimeReflectionObject(from: parameter, as: RuntimeKParameterBox.self)?.arrayComponentType == 0)
        let map: Int
        if explicit {
            let array = kk_array_new(0)
            runtimeRegisterArrayType(rawValue: array, typeID: runtimeStableNominalTypeID(fqName: "kotlin.Array"))
            _ = __kk_array_tag_component(array, __kk_array_component_type(2, 0))
            map = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [array]))
        } else {
            map = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        }
        let counterBox = try #require(runtimeArrayBox(from: counter))
        let before = counterBox[0]
        var thrown = 0
        #expect(__kk_kcallable_call_by(raw, map, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        #expect(counterBox[0] == before, "invalid metadata rejects before the target callable executes")
    }

}

private func processArgumentsWholeArrayBridge(
    _ environment: Int, _ arguments: Int, _ mask: Int, _ thrown: UnsafeMutablePointer<Int>?
) -> Int {
    thrown?.pointee = 0
    if let observed = runtimeArrayBox(from: environment) {
        observed[0] += 1
        observed[1] = mask
    }
    return kk_list_get(arguments, 0, nil)
}

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeProcessArgumentsCallByTests {
    private func list(_ values: [Int]) -> Int {
        registerRuntimeObject(RuntimeListBox(elements: values))
    }

    private func arguments(_ values: [String]) -> Int {
        let strings = ["program"] + values
        let buffers = strings.map { text -> UnsafeMutablePointer<UInt8> in
            let bytes = Array(text.utf8) + [0]
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
            bytes.withUnsafeBufferPointer { buffer.initialize(from: $0.baseAddress!, count: $0.count) }
            return buffer
        }
        let argv = UnsafeMutablePointer<UnsafePointer<UInt8>?>.allocate(capacity: buffers.count + 1)
        argv.initialize(repeating: nil, count: buffers.count + 1)
        for (index, buffer) in buffers.enumerated() { argv[index] = UnsafePointer(buffer) }
        defer {
            argv.deinitialize(count: buffers.count + 1)
            argv.deallocate()
            for buffer in buffers { buffer.deallocate() }
        }
        return __kk_process_args_from_argv(Int32(strings.count), UnsafeRawPointer(argv))
    }

    @Test(arguments: [
        [String](),
        ["", "日本語😀"],
    ])
    func cliArgumentsAreAcceptedAsTheWholeStringVarargArray(expected: [String]) throws {
        // The foreign argv buffers have been freed before callBy uses the array.
        let array = arguments(expected)
        let box = try #require(runtimeArrayBox(from: array))
        let stringComponent = __kk_array_component_type(2, 0)
        #expect(stringComponent != 0)
        #expect(box.componentType == stringComponent)
        #expect(box.elements.compactMap(runtimeStringFromRaw) == expected)
        let arrayTypeID = runtimeStableNominalTypeID(fqName: "kotlin.Array")
        #expect(runtimeArrayHasType(rawValue: array, typeID: arrayTypeID))
        let token = Int(RuntimeTypeTokenEncoding.nominalBase
            | ((arrayTypeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift))
        let parameter = __kk_kparameter_create_typed(
            0, runtimeMakeStringRaw("values"), runtimeMakeStringRaw("kotlin.Array"), 2, 2, token
        )
        _ = __kk_kparameter_set_array_component(parameter, stringComponent)
        let observed = kk_array_new(2)
        let function = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 1))
        let callable = kk_callable_ref_tag_kfunction(function, runtimeMakeStringRaw("words"),
            runtimeMakeStringRaw("kotlin.Array"), 1, 0)
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = processArgumentsWholeArrayBridge
        _ = __kk_kcallable_register(callable, unsafeBitCast(bridge, to: Int.self), observed,
            list([parameter]), list([]), 1, 0, 0, list([]))
        let map = registerRuntimeObject(RuntimeMapBox(keys: [parameter], values: [array]))
        var thrown = 0
        let returned = __kk_kcallable_call_by(callable, map, &thrown)
        #expect(thrown == 0)
        #expect(returned == array, "Reflection passes the entire argv array without copying")
        let observation = try #require(runtimeArrayBox(from: observed))
        #expect(observation[0] == 1)
        #expect(observation[1] == 0, "An explicit array does not set a default mask")
        #expect(box.elements.count == expected.count)
        _ = __kk_array_tag_component(array, __kk_array_component_type(1, 0))
        #expect(box.componentType == stringComponent, "The allocation component cannot be widened")
    }
}

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeLegacyKFunctionCallGuardTests {
    private func call(_ handle: Int, _ args: [Int], _ thrown: UnsafeMutablePointer<Int>?) -> Int {
        switch args.count {
        case 0: return __kk_kfunction_call_0(handle, thrown)
        case 1: return __kk_kfunction_call_1(handle, args[0], thrown)
        case 2: return __kk_kfunction_call_2(handle, args[0], args[1], thrown)
        default: return __kk_kfunction_call_3(handle, args[0], args[1], args[2], thrown)
        }
    }

    private func entryPoint(arity: Int, closure: Bool) -> Int {
        switch (arity, closure) {
        case (0, false):
            let fn: KKThunkEntryPoint = { _ in 10 }
            return unsafeBitCast(fn, to: Int.self)
        case (1, false):
            let fn: KKFunctionEntryPoint1 = { a, _ in 10 + 2 * a }
            return unsafeBitCast(fn, to: Int.self)
        case (2, false):
            let fn: KKFunctionEntryPoint2 = { a, b, _ in 10 + 2 * a + 3 * b }
            return unsafeBitCast(fn, to: Int.self)
        case (3, false):
            let fn: KKFunctionEntryPoint3 = { a, b, c, _ in 10 + 2 * a + 3 * b + 4 * c }
            return unsafeBitCast(fn, to: Int.self)
        case (0, true):
            let fn: KKClosureThunkEntryPoint = { r, _ in runtimeArrayBox(from: r)?.elements.first ?? -100 }
            return unsafeBitCast(fn, to: Int.self)
        case (1, true):
            let fn: KKClosureFunctionEntryPoint1 = { r, a, _ in (runtimeArrayBox(from: r)?.elements.first ?? -100) + 2 * a }
            return unsafeBitCast(fn, to: Int.self)
        case (2, true):
            let fn: KKClosureFunctionEntryPoint2 = { r, a, b, _ in (runtimeArrayBox(from: r)?.elements.first ?? -100) + 2 * a + 3 * b }
            return unsafeBitCast(fn, to: Int.self)
        default:
            let fn: KKClosureFunctionEntryPoint3 = { r, a, b, c, _ in (runtimeArrayBox(from: r)?.elements.first ?? -100) + 2 * a + 3 * b + 4 * c }
            return unsafeBitCast(fn, to: Int.self)
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func directAndVarargDispatchRetainPlainAndClosureArguments(arity: Int) {
        let args = Array([1, 2, 3].prefix(arity))
        let list = registerRuntimeObject(RuntimeListBox(elements: args))
        let offsets = [0, 2, 8, 20]
        for closure in [false, true] {
            let environment = kk_array_new(1)
            runtimeArrayBox(from: environment)?[0] = 20
            let raw = registerRuntimeObject(RuntimeKFunctionBox(
                nameRaw: 0, arity: arity, fnPtr: entryPoint(arity: arity, closure: closure),
                closureRaw: closure ? environment : 0
            ))
            let expected = (closure ? 20 : 10) + offsets[arity]
            var thrown = 0
            #expect(call(raw, args, &thrown) == expected)
            #expect(thrown == 0)
            #expect(__kk_kfunction_call_vararg(raw, list, &thrown) == expected)
            #expect(thrown == 0)
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func directGuardKeepsWrongArityBeforeUnavailablePointer(arity: Int) {
        let args = Array([1, 2, 3].prefix(arity))
        let list = registerRuntimeObject(RuntimeListBox(elements: args))
        let wrongArity = (arity + 1) % 4
        let wrong = registerRuntimeObject(RuntimeKFunctionBox(nameRaw: 0, arity: wrongArity))
        let missing = registerRuntimeObject(RuntimeKFunctionBox(nameRaw: 0, arity: arity))
        var thrown = 0
        #expect(call(wrong, args, &thrown) == runtimeNullSentinelInt)
        #expect(runtimeReflectionObject(from: thrown, as: RuntimeIllegalArgumentExceptionBox.self) != nil)
        #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == "KFunction expects \(wrongArity) argument(s) but call() was invoked with \(arity).")
        #expect(call(missing, args, &thrown) == runtimeNullSentinelInt)
        #expect(runtimeReflectionObject(from: thrown, as: RuntimeUnsupportedOperationExceptionBox.self) != nil)
        #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == "KFunction has no callable function pointer.")
        #expect(__kk_kfunction_call_vararg(wrong, list, &thrown) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == "KFunction expects \(wrongArity) argument(s) but call() was invoked with \(arity).")
        #expect(call(list, args, &thrown) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == "Invalid KFunction handle.")
    }

    @Test func fullCreationAndVarargKeepListAdmissionAndFallbacks() throws {
        let parameter = __kk_kparameter_create(0, 0, 0, 0, 2)
        let parameters = registerRuntimeObject(RuntimeListBox(elements: [parameter]))
        let empty = registerRuntimeObject(RuntimeListBox(elements: []))
        let wrong = runtimeMakeStringRaw("not a list")
        let tagged = kk_box_int(12_346)
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        let withParameter = __kk_kfunction_create_full(0, 1, 0, 0, entryPoint(arity: 1, closure: false), 0, parameters, 0)
        #expect(runtimeReflectionObject(from: withParameter, as: RuntimeKFunctionBox.self)?.parameterRaws == [parameter])
        let function = __kk_kfunction_create_full(0, 0, 0, 0, entryPoint(arity: 0, closure: false), 0, empty, 0)
        for raw in [0, runtimeNullSentinelInt, empty, wrong, tagged] {
            let created = __kk_kfunction_create_full(0, 0, 0, 0, 0, 0, raw, 0)
            #expect(runtimeReflectionObject(from: created, as: RuntimeKFunctionBox.self)?.parameterRaws == [])
        }
        for raw in [0, runtimeNullSentinelInt, empty] {
            var thrown = 0
            #expect(__kk_kfunction_call_vararg(function, raw, &thrown) == 10)
            #expect(thrown == 0)
        }
        for raw in [wrong, tagged] {
            var thrown = 0
            #expect(__kk_kfunction_call_vararg(function, raw, &thrown) == runtimeNullSentinelInt)
            #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == "Invalid argument list handle in KFunction.call().")
            #expect(__kk_kfunction_call_vararg(function, raw, nil) == runtimeNullSentinelInt)
        }
    }

    @Test func successfulValidationDoesNotClearCallbackThrownSlot() {
        let fn: KKFunctionEntryPoint1 = { _, thrown in
            thrown?.pointee = runtimeAllocateIllegalStateException(message: "call guard probe")
            return runtimeNullSentinelInt
        }
        let raw = registerRuntimeObject(RuntimeKFunctionBox(nameRaw: 0, arity: 1, fnPtr: unsafeBitCast(fn, to: Int.self)))
        let list = registerRuntimeObject(RuntimeListBox(elements: [1]))
        var thrown = 0
        #expect(__kk_kfunction_call_1(raw, 1, &thrown) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == "call guard probe")
        #expect(__kk_kfunction_call_vararg(raw, list, &thrown) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_throwable_message(thrown)) == "call guard probe")
    }
}

@Suite(.runtimeIsolation(.metadataOnly, resetAdditionalState: { kk_runtime_reset_delegate() }))
struct RuntimeCallableMetadataReleaseTests {
    @Test(arguments: [false, true])
    func releasedPropertyOwnerDropsOnlyItsOwnCallableMetadata(cached: Bool) {
        let name = runtimeMakeStringRaw("owned property")
        let type = runtimeMakeStringRaw("kotlin.Int")
        let otherName = runtimeMakeStringRaw("live property")
        let property = cached
            ? kk_kproperty_stub_create_cached(name, type, runtimeMakeStringRaw("owned property identity"))
            : kk_kproperty_stub_create(name, type)
        let other = kk_kproperty_stub_create(otherName, type)
        let rawEntry: KKThunkEntryPoint = { _ in 1 }
        let entry = unsafeBitCast(rawEntry, to: Int.self)
        let entryName = runtimeMakeStringRaw("raw function")
        _ = kk_callable_ref_tag_kproperty(property, name, type, 0)
        _ = kk_callable_ref_tag_kproperty(other, otherName, type, 0)
        _ = kk_callable_ref_tag_kfunction(entry, entryName, type, 0, 0)
        #expect(__kk_kcallable_get_name(property) == name)
        #expect(__kk_kcallable_get_name(other) == otherName)
        #expect(__kk_kcallable_get_name(entry) == entryName)
        #expect(runtimeStorage.withDelegateLock { $0.callableRefMetadataByValue[property] != nil })

        if cached {
            kk_runtime_reset_metadata()
        } else {
            #expect(runtimeReleaseObject(property))
        }
        // Inspect registry and metadata by integer key only, before allocating
        // any replacement. Never call through or dereference the released owner.
        #expect(!isRegisteredRuntimeObjectPointer(property))
        #expect(runtimeStorage.withDelegateLock { $0.callableRefMetadataByValue[property] == nil })
        #expect(runtimeStorage.withDelegateLock { $0.callableRefMetadataByValue[other]?.nameRaw == otherName })
        #expect(runtimeStorage.withDelegateLock { $0.callableRefMetadataByValue[entry]?.nameRaw == entryName })
        #expect(__kk_kcallable_get_name(other) == otherName)
        #expect(__kk_kcallable_get_name(entry) == entryName)
        #expect(runtimeReleaseObject(other))
    }
}
