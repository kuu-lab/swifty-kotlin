@testable import Runtime
import Testing

private func callableSumBridge(_ environment: Int, _ arguments: Int, _ mask: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    thrown?.pointee = 0
    let first = mask & 1 == 0 ? kk_unbox_int(kk_list_get(arguments, 0, nil)) : 8
    let second = mask & 2 == 0 ? kk_unbox_int(kk_list_get(arguments, 1, nil)) : 2
    return kk_box_int(first + second + environment)
}

private func callableThrowingBridge(_: Int, _: Int, _: Int, _ thrown: UnsafeMutablePointer<Int>?) -> Int {
    thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "boom")
    return runtimeNullSentinelInt
}

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeCallableInvocationTests {
    private func list(_ elements: [Int]) -> Int {
        registerRuntimeObject(RuntimeListBox(elements: elements))
    }

    private func function() -> (Int, [Int]) {
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 2))
        let tagged = kk_callable_ref_tag_kfunction(raw, runtimeMakeStringRaw("sum"), runtimeMakeStringRaw("kotlin.Int"), 2, 0)
        let parameters = (0..<2).map {
            __kk_kparameter_create($0, runtimeMakeStringRaw($0 == 0 ? "a" : "b"), runtimeMakeStringRaw("kotlin.Int"), 1, 2)
        }
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableSumBridge
        _ = __kk_kcallable_register(tagged, unsafeBitCast(bridge, to: Int.self), 0, list(parameters), list([]), 1, 0, 0, list([]))
        return (tagged, parameters)
    }

    @Test func callAndCallByUseRegisteredBridgeAndDefaultMask() {
        let (raw, parameters) = function()
        var thrown = 0
        #expect(kk_unbox_int(__kk_kcallable_call(raw, list([kk_box_int(3), kk_box_int(4)]), &thrown)) == 7)
        #expect(thrown == 0)
        let map = registerRuntimeObject(RuntimeMapBox(keys: [parameters[1]], values: [kk_box_int(11)]))
        #expect(kk_unbox_int(__kk_kcallable_call_by(raw, map, &thrown)) == 19)
        #expect(thrown == 0)
        let emptyMap = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        #expect(kk_unbox_int(__kk_kcallable_call_by(raw, emptyMap, &thrown)) == 10)
        #expect(thrown == 0)
        #expect(__kk_kcallable_get_metadata(raw, 0) != 0)
        #expect(__kk_kcallable_get_metadata(raw, 3) == 1)
        #expect(__kk_kcallable_get_metadata(raw, 4) == 0)
        #expect(__kk_kcallable_get_metadata(raw, 5) == 0)
        #expect(__kk_kcallable_get_metadata(raw, 6) == 0)
    }

    @Test func boxedReferencePreservesCompleteReflectionMetadataWithoutDescription() {
        let (source, parameters) = function()
        let wrapper = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 1, closureRaw: 0, arity: 2))
        __kk_function_copy_description(source, wrapper)
        #expect(__kk_kcallable_get_name(wrapper) == __kk_kcallable_get_name(source))
        #expect(runtimeStorage.withDelegateLock { state in
            state.callableRefMetadataByValue[wrapper]?.returnTypeRaw == state.callableRefMetadataByValue[source]?.returnTypeRaw
        })
        #expect(__kk_kcallable_get_metadata(wrapper, 0) == __kk_kcallable_get_metadata(source, 0))
        var thrown = 0
        #expect(kk_unbox_int(__kk_kcallable_call(wrapper, list([kk_box_int(3), kk_box_int(4)]), &thrown)) == 7)
        #expect(thrown == 0)
        let map = registerRuntimeObject(RuntimeMapBox(keys: [parameters[1]], values: [kk_box_int(11)]))
        #expect(kk_unbox_int(__kk_kcallable_call_by(wrapper, map, &thrown)) == 19)
        #expect(thrown == 0)
    }

    @Test func callableAnnotationsPreserveRecordsThroughBoxing() throws {
        let (source, _) = function()
        _ = __kk_kcallable_register_single_annotation(
            source, runtimeMakeStringRaw("sample.Marker"), runtimeMakeStringRaw("value=7"), 1
        )
        _ = __kk_kcallable_register_single_annotation(
            source, runtimeMakeStringRaw("kotlin.Metadata"), runtimeMakeStringRaw(""), 0
        )
        let wrapper = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 1, closureRaw: 0, arity: 2))
        __kk_function_copy_description(source, wrapper)
        for raw in [source, wrapper] {
            let annotations = try #require(runtimeReflectionObject(
                from: __kk_kcallable_get_metadata(raw, 12), as: RuntimeListBox.self
            ))
            #expect(annotations.elements.count == 1)
            let annotationRaw = try #require(annotations.elements.first)
            let annotation = try #require(runtimeReflectionObject(from: annotationRaw, as: RuntimeAnnotationBox.self))
            #expect(annotation.annotationFQName == "sample.Marker")
            #expect(annotation.arguments == ["value=7"])
        }
        let (plain, _) = function()
        let empty = try #require(runtimeReflectionObject(
            from: __kk_kcallable_get_metadata(plain, 12), as: RuntimeListBox.self
        ))
        #expect(empty.elements.isEmpty)
    }

    @Test func invalidArityAndMissingRequiredArgumentsThrow() {
        let (raw, _) = function()
        var thrown = 0
        #expect(__kk_kcallable_call(raw, list([]), &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        let required = __kk_kparameter_create(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2)
        let optional = __kk_kparameter_create(1, runtimeMakeStringRaw("b"), runtimeMakeStringRaw("kotlin.Int"), 1, 2)
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableSumBridge
        _ = __kk_kcallable_register(raw, unsafeBitCast(bridge, to: Int.self), 0, list([required, optional]), list([]), 1, 0, 0, list([]))
        let emptyMap = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        #expect(__kk_kcallable_call_by(raw, emptyMap, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
    }

    @Test func bridgeExceptionsPropagateWithoutChangingUserObjects() {
        let (raw, _) = function()
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableThrowingBridge
        _ = __kk_kcallable_register(raw, unsafeBitCast(bridge, to: Int.self), 0, list([]), list([]), 1, 0, 0, list([]))
        var thrown = 0
        #expect(__kk_kcallable_call(raw, list([kk_box_int(1), kk_box_int(2)]), &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        #expect(__kk_kcallable_is_runtime(raw) == 1)
        #expect(__kk_kcallable_is_runtime(list([])) == 0)
    }

    @Test func typedParametersRejectWrongTypesAndNull() {
        let (raw, _) = function()
        let required = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3)
        let optional = __kk_kparameter_create_typed(1, runtimeMakeStringRaw("b"), runtimeMakeStringRaw("kotlin.Int"), 1, 2, 3)
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableSumBridge
        _ = __kk_kcallable_register(raw, unsafeBitCast(bridge, to: Int.self), 0, list([required, optional]), list([]), 1, 0, 0, list([]))
        var thrown = 0
        #expect(__kk_kcallable_call(raw, list([runtimeMakeStringRaw("wrong"), kk_box_int(1)]), &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        #expect(__kk_kcallable_call(raw, list([runtimeNullSentinelInt, kk_box_int(1)]), &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        let map = registerRuntimeObject(RuntimeMapBox(keys: [required], values: [runtimeMakeStringRaw("wrong")]))
        #expect(__kk_kcallable_call_by(raw, map, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
    }

    @Test func callByMatchesParametersFromEquivalentReferencesOnly() {
        let (raw, _) = function()
        let parameter = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3, 123)
        let optional = __kk_kparameter_create_typed(1, runtimeMakeStringRaw("b"), runtimeMakeStringRaw("kotlin.Int"), 1, 2, 3, 123)
        let equivalent = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3, 123)
        let unrelated = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3, 124)
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableSumBridge
        _ = __kk_kcallable_register(raw, unsafeBitCast(bridge, to: Int.self), 0, list([parameter, optional]), list([]), 1, 0, 0, list([]))
        var thrown = 0
        let matching = registerRuntimeObject(RuntimeMapBox(keys: [equivalent], values: [kk_box_int(5)]))
        #expect(kk_unbox_int(__kk_kcallable_call_by(raw, matching, &thrown)) == 7)
        #expect(thrown == 0)
        let foreign = registerRuntimeObject(RuntimeMapBox(keys: [unrelated], values: [kk_box_int(5)]))
        #expect(__kk_kcallable_call_by(raw, foreign, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
    }

    /// Registers a `KMutableProperty`-style callable reference (`C::w`):
    /// `kind == .property` with a receiver parameter, a setter invoker, and a
    /// compiler-style setter parameter list (distinct boxes carrying the
    /// setter's own `callableOwner` token). `member` sets flags bit6, the
    /// marker the compiler emits for class-owned properties (KUU-4091).
    private func mutableProperty(member: Bool, name: String = "w") -> (Int, [Int], [Int], Int) {
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 1))
        let tagged = kk_callable_ref_tag_kproperty(raw, runtimeMakeStringRaw(name), runtimeMakeStringRaw("kotlin.Int"), 1)
        let parameters = [
            __kk_kparameter_create_typed(0, runtimeNullSentinelInt, runtimeMakeStringRaw("C"), 0, 0, 0, 41),
        ]
        let setterParameters = [
            __kk_kparameter_create_typed(0, runtimeNullSentinelInt, runtimeMakeStringRaw("C"), 0, 0, 0, 42),
            __kk_kparameter_create_typed(1, runtimeNullSentinelInt, runtimeMakeStringRaw("kotlin.Int"), 0, 2, 0, 42),
        ]
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableSumBridge
        let bridgeRaw = unsafeBitCast(bridge, to: Int.self)
        let flags = member ? (1 | 64) : 1
        _ = __kk_kcallable_register(
            tagged, bridgeRaw, 0, list(parameters), list([]), flags, 0, bridgeRaw, list(setterParameters)
        )
        let parametersListRaw = runtimeStorage.withDelegateLock {
            $0.callableRefMetadataByValue[tagged]?.parameters ?? 0
        }
        return (tagged, parameters, setterParameters, parametersListRaw)
    }

    /// KUU-4091 — member-property accessors are descriptor-backed KCallables
    /// on the JVM: `ref.getter.parameters[i]` is a different object than
    /// `ref.parameters[i]`, owns a getter-distinct callable token, and points
    /// its callable handle at the accessor so `of <callable>` renders
    /// `fun Owner.`<get-x>``. Accessors are cached on the reference.
    @Test func memberPropertyAccessorParametersAreAccessorOwned() throws {
        let (prop, parameters, setterParameters, parametersListRaw) = mutableProperty(member: true)
        __kk_function_set_description(prop, runtimeMakeStringRaw("var C.w: kotlin.Int"), 0)

        let getter = __kk_kcallable_get_metadata(prop, 9)
        #expect(getter != 0)
        #expect(__kk_kcallable_get_metadata(prop, 9) == getter)
        #expect(__kk_kcallable_get_metadata(getter, 0) != parametersListRaw)
        let getterParameters = try #require(
            runtimeReflectionObject(from: __kk_kcallable_get_metadata(getter, 0), as: RuntimeListBox.self)
        )
        let getterInstance = try #require(getterParameters.elements.first)
        #expect(getterInstance != parameters[0])
        let getterInstanceBox = try #require(runtimeKParameterBox(from: getterInstance))
        let propertyInstanceBox = try #require(runtimeKParameterBox(from: parameters[0]))
        #expect(getterInstanceBox.callableOwner == ~propertyInstanceBox.callableOwner)
        #expect(getterInstanceBox.callableRaw == getter)
        #expect(__kk_kparameter_get_index(getterInstance) == 0)
        #expect(__kk_kparameter_get_kind(getterInstance) == __kk_kparameter_get_kind(parameters[0]))
        #expect(runtimeFunctionDescription(getter) == "fun C.`<get-w>`(): kotlin.Int")

        let setter = __kk_kcallable_get_metadata(prop, 10)
        #expect(setter != 0)
        #expect(__kk_kcallable_get_metadata(prop, 10) == setter)
        let setterList = try #require(
            runtimeReflectionObject(from: __kk_kcallable_get_metadata(setter, 0), as: RuntimeListBox.self)
        )
        #expect(setterList.elements == setterParameters)
        for element in setterParameters {
            #expect(runtimeKParameterBox(from: element)?.callableRaw == setter)
        }
        #expect(runtimeFunctionDescription(setter) == "fun C.`<set-w>`(kotlin.Int): kotlin.Unit")
    }

    /// KUU-4091 — top-level/extension properties use kotlin-reflect's
    /// metadata-backed model: the getter serves `property.parameters`
    /// (literally shared), and the setter serves the receiver parameters plus
    /// its own accessor-owned value parameter.
    @Test func topLevelPropertyAccessorParametersShareReceivers() throws {
        let (prop, parameters, setterParameters, parametersListRaw) = mutableProperty(member: false, name: "mext")
        __kk_function_set_description(prop, runtimeMakeStringRaw("var kotlin.String.mext: kotlin.Int"), 0)

        let getter = __kk_kcallable_get_metadata(prop, 9)
        #expect(getter != 0)
        #expect(__kk_kcallable_get_metadata(getter, 0) == parametersListRaw)
        #expect(runtimeFunctionDescription(getter) == "fun kotlin.String.`<get-mext>`(): kotlin.Int")

        let setter = __kk_kcallable_get_metadata(prop, 10)
        #expect(setter != 0)
        let setterList = try #require(
            runtimeReflectionObject(from: __kk_kcallable_get_metadata(setter, 0), as: RuntimeListBox.self)
        )
        #expect(setterList.elements == parameters + [setterParameters[1]])
        #expect(setterList.elements[0] == parameters[0])
        #expect(runtimeKParameterBox(from: setterParameters[1])?.callableRaw == setter)
        // The shared receiver keeps pointing at the property.
        #expect(runtimeKParameterBox(from: parameters[0])?.callableRaw == prop)
        #expect(runtimeFunctionDescription(setter) == "fun kotlin.String.`<set-mext>`(kotlin.Int): kotlin.Unit")
    }

    /// KUU-4069 — kotlin-reflect's `KParameter` has value semantics on the JVM
    /// (`ReflectKParameter.equals` compares owning callable + index), so two
    /// parameter boxes produced by separate evaluations of the same callable
    /// reference must satisfy `==`, share a hashCode, and be interchangeable
    /// map keys — plus render the JVM `toString` shape.
    @Test func kParameterBoxesCompareByCallableAndIndex() {
        let first = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3, 123)
        let equivalent = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3, 123)
        let otherIndex = __kk_kparameter_create_typed(1, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3, 123)
        let otherCallable = __kk_kparameter_create_typed(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3, 124)
        let ownerless = __kk_kparameter_create(0, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2)
        #expect(runtimeValuesEqual(first, equivalent))
        #expect(!runtimeValuesEqual(first, otherIndex))
        #expect(!runtimeValuesEqual(first, otherCallable))
        #expect(!runtimeValuesEqual(first, ownerless))
        #expect(!runtimeValuesEqual(first, runtimeMakeStringRaw("not a parameter")))
        #expect(!runtimeValuesEqual(first, runtimeNullSentinelInt))
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(equivalent, 0))
        #expect(kk_any_hashCode(first, 0) == 31 * 123) // owner/index hash, no additional discriminator
        let map = registerRuntimeObject(RuntimeMapBox(keys: [equivalent], values: [kk_box_int(5)]))
        #expect(runtimeMapBox(from: map)?.index(ofRawKey: first) != nil)
    }

    @Test func kParameterToStringRendersJvmShapePerKind() {
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 2))
        let tagged = kk_callable_ref_tag_kfunction(raw, runtimeMakeStringRaw("sum"), runtimeMakeStringRaw("kotlin.Int"), 2, 0)
        __kk_function_set_description(tagged, runtimeMakeStringRaw("fun sum(kotlin.Int, kotlin.Int): kotlin.Int"), 0)
        let parameters = [
            __kk_kparameter_create_typed(0, runtimeNullSentinelInt, runtimeMakeStringRaw("C"), 0, 0, 3),
            __kk_kparameter_create_typed(1, runtimeNullSentinelInt, runtimeMakeStringRaw("kotlin.String"), 0, 1, 3),
            __kk_kparameter_create_typed(2, runtimeMakeStringRaw("a"), runtimeMakeStringRaw("kotlin.Int"), 0, 2, 3),
        ]
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = callableSumBridge
        _ = __kk_kcallable_register(tagged, unsafeBitCast(bridge, to: Int.self), 0, list(parameters), list([]), 1, 0, 0, list([]))
        #expect(runtimeElementToString(parameters[0]) == "instance parameter of fun sum(kotlin.Int, kotlin.Int): kotlin.Int")
        #expect(runtimeElementToString(parameters[1]) == "extension receiver parameter of fun sum(kotlin.Int, kotlin.Int): kotlin.Int")
        #expect(runtimeElementToString(parameters[2]) == "parameter #2 a of fun sum(kotlin.Int, kotlin.Int): kotlin.Int")
        let anonymous = __kk_kparameter_create(1, runtimeNullSentinelInt, runtimeMakeStringRaw("kotlin.Int"), 0, 2)
        #expect(runtimeElementToString(anonymous) == "parameter #1 null")
    }
}

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeReflectionTypeMetadataTests {
    private func makeRuntimeString(_ value: String) -> Int {
        let utf8 = Array(value.utf8)
        return utf8.withUnsafeBufferPointer { buffer in
            Int(bitPattern: kk_string_from_utf8(buffer.baseAddress!, Int32(buffer.count)))
        }
    }

    private func nominalToken(_ typeID: Int64) -> Int {
        Int(truncatingIfNeeded: (typeID << 9) | 6)
    }

    @Test func reflectedAnnotationClassUsesDeclaredIdentity() throws {
        let fqName = "sample.KUU1317Marker"
        let token = nominalToken(runtimeStableNominalTypeID(fqName: fqName))
        _ = __kk_kclass_register_metadata(
            token, makeRuntimeString(fqName), makeRuntimeString("KUU1317Marker"),
            0, 1 << 6, 0, 0, 0
        )
        let expected = __kk_kclass_create(token, 0)
        for cachedClass in [0, expected] {
            let value = registerRuntimeObject(RuntimeAnnotationBox(
                annotationFQName: fqName, arguments: [], annotationClassRaw: cachedClass
            ))
            let klass = __kk_kclass_of(value, Int(RuntimeTypeTokenEncoding.anyBase), makeRuntimeString("Any"))
            #expect(klass == expected)
            #expect(runtimeRenderAnyForPrint(__kk_kclass_simple_name(klass)) == "KUU1317Marker")
            #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(klass)) == fqName)
        }
    }

    @Test func boundClassReferencesUseThrowableIdentityInsteadOfCatchType() throws {
        let exceptions: [(RuntimeThrowableBox, String)] = [
            (RuntimeIllegalArgumentExceptionBox(message: "argument"), "java.lang.IllegalArgumentException"),
            (RuntimeIllegalStateExceptionBox(message: "state"), "java.lang.IllegalStateException"),
        ]
        let fallback = nominalToken(runtimeStableNominalTypeID(fqName: "kotlin.Exception"))
        for (exception, displayName) in exceptions {
            let value = registerRuntimeObject(exception)
            let klass = __kk_kclass_of(value, fallback, makeRuntimeString("Exception"))
            let expectedToken = nominalToken(runtimeStableNominalTypeID(fqName: exception.exceptionFQName))
            #expect(try #require(runtimeKClassBox(from: klass)).typeToken == expectedToken)
            #expect(klass == __kk_kclass_create(expectedToken, 0))
            #expect(runtimeRenderAnyForPrint(__kk_kclass_simple_name(klass)) == displayName.split(separator: ".").last.map(String.init))
            #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(klass)) == displayName)
        }
    }

    @Test func boundClassReferencesUseBoxedPrimitiveIdentity() throws {
        let values: [(Int, Int64)] = [
            (kk_box_int(1), RuntimeTypeTokenEncoding.intBase),
            (kk_box_byte(1), RuntimeTypeTokenEncoding.byteBase),
            (kk_box_short(1), RuntimeTypeTokenEncoding.shortBase),
            (kk_box_uint(1), RuntimeTypeTokenEncoding.uintBase),
            (kk_box_ubyte(1), RuntimeTypeTokenEncoding.ubyteBase),
            (kk_box_ushort(1), RuntimeTypeTokenEncoding.ushortBase),
            (kk_box_long(1), RuntimeTypeTokenEncoding.longBase),
            (kk_box_ulong(1), RuntimeTypeTokenEncoding.ulongBase),
            (kk_box_double(1), RuntimeTypeTokenEncoding.doubleBase),
            (kk_box_float(1), RuntimeTypeTokenEncoding.floatBase),
            (kk_box_bool(1), RuntimeTypeTokenEncoding.booleanBase),
            (kk_box_char(65), RuntimeTypeTokenEncoding.charBase),
            (makeRuntimeString("x"), RuntimeTypeTokenEncoding.stringBase),
            (kk_box_unit(0), RuntimeTypeTokenEncoding.unitBase),
        ]
        for (value, base) in values {
            let klass = __kk_kclass_of(value, Int(RuntimeTypeTokenEncoding.anyBase), 0)
            #expect(try #require(runtimeKClassBox(from: klass)).typeToken == Int(base))
            #expect(klass == __kk_kclass_create(Int(base), 0))
        }
    }

    @Test func boundClassReferencesUseNominalMetadataInsteadOfStaticHint() throws {
        let typeID: Int64 = 73001
        let token = nominalToken(typeID)
        _ = __kk_kclass_register_metadata(
            token, makeRuntimeString("sample.Derived"), makeRuntimeString("Derived"),
            0, 0, 0, 0, 0
        )
        let value = kk_object_new(0, Int(typeID))
        let klass = __kk_kclass_of(value, Int(RuntimeTypeTokenEncoding.anyBase), makeRuntimeString("Any"))
        #expect(try #require(runtimeKClassBox(from: klass)).typeToken == token)
        #expect(runtimeRenderAnyForPrint(__kk_kclass_simple_name(klass)) == "Derived")
        #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(klass)) == "sample.Derived")
    }

    @Test func kclassToStringUsesQualifiedNamesAcrossRenderers() {
        let cases: [(Int, String)] = [
            (Int(RuntimeTypeTokenEncoding.stringBase), "kotlin.String"),
            (Int(RuntimeTypeTokenEncoding.intBase), "kotlin.Int"),
        ]
        for (token, name) in cases {
            let klass = __kk_kclass_create(token, makeRuntimeString("IgnoredHint"))
            let expected = "class \(name)"
            #expect(runtimeElementToString(klass) == expected)
            #expect(runtimeRenderAnyForPrint(klass) == expected)
            #expect(extractString(from: kk_any_to_string(klass, 0)) == expected)
        }

        let token = nominalToken(73002)
        let klass = __kk_kclass_create(token, makeRuntimeString("Sample"))
        _ = __kk_kclass_register_metadata(
            token, makeRuntimeString("sample.Sample"), makeRuntimeString("Sample"),
            0, 0, 0, 0, 0
        )
        #expect(runtimeElementToString(klass) == "class sample.Sample")
        #expect(runtimeRenderAnyForPrint(klass) == "class sample.Sample")
        #expect(extractString(from: kk_any_to_string(klass, 0)) == "class sample.Sample")
    }

    @Test func callableRegistrationRecognizesAllNominalFamilies() {
        let names = [
            "KCallable", "KFunction", "KConstructor", "KProperty", "KMutableProperty",
            "KProperty0", "KProperty1", "KProperty2", "KMutableProperty0", "KMutableProperty1",
            "KMutableProperty2",
        ] + (0...22).flatMap { ["KFunction\($0)", "KSuspendFunction\($0)"] }
        let ids = names.map { runtimeStableNominalTypeID(fqName: "kotlin.reflect.\($0)") }
        #expect(Set(ids).count == 57)
        for id in ids {
            // Registration coverage only: these synthetic objects are never invoked as callables.
            let raw = registerRuntimeObject(RuntimeObjectBox(length: 0, classID: id), typeID: id)
            #expect(runtimeRegisteredInterfaceSlot(objectRaw: raw, interfaceTypeID: kCallableRuntimeTypeID) == 0)
        }
        for id in [kClassRuntimeTypeID, kTypeRuntimeTypeID, kParameterRuntimeTypeID] {
            let raw = registerRuntimeObject(RuntimeObjectBox(length: 0, classID: id), typeID: id)
            #expect(runtimeRegisteredInterfaceSlot(objectRaw: raw, interfaceTypeID: kCallableRuntimeTypeID) == nil)
        }
    }

    @Test func reflectionBoxesCarryNominalHierarchyAndSharedNameDispatch() {
        registerReflectionRuntimeTypeMetadata()

        let functionName = makeRuntimeString("run")
        let propertyName = makeRuntimeString("value")
        let constructorName = makeRuntimeString("<init>")
        let function = __kk_kfunction_create(
            functionName, 0, makeRuntimeString("kotlin.String"), 0, 0, 0
        )
        let property = kk_kproperty_stub_create(propertyName, makeRuntimeString("kotlin.Int"))
        let kclass = __kk_kclass_create(71001, makeRuntimeString("Sample"))
        let constructor = __kk_kconstructor_create(
            constructorName, 0, makeRuntimeString("Sample"), 0, 1, 0, kclass
        )

        #expect(runtimeObjectTypeID(rawValue: function) == kFunctionRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: property) == kPropertyRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: constructor) == kConstructorRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: kclass) == kClassRuntimeTypeID)

        #expect(kk_op_is(function, nominalToken(kCallableRuntimeTypeID)) == 1)
        #expect(kk_op_is(function, nominalToken(kFunctionRuntimeTypeID)) == 1)
        #expect(kk_op_is(property, nominalToken(kCallableRuntimeTypeID)) == 1)
        #expect(kk_op_is(property, nominalToken(kPropertyRuntimeTypeID)) == 1)
        #expect(kk_op_is(constructor, nominalToken(kCallableRuntimeTypeID)) == 1)
        #expect(kk_op_is(constructor, nominalToken(kFunctionRuntimeTypeID)) == 1)
        #expect(kk_op_is(constructor, nominalToken(kConstructorRuntimeTypeID)) == 1)
        #expect(kk_op_is(kclass, nominalToken(kClassifierRuntimeTypeID)) == 1)

        #expect(__kk_kcallable_get_name(function) == functionName)
        #expect(__kk_kcallable_get_name(property) == propertyName)
        #expect(__kk_kcallable_get_name(constructor) == constructorName)

        let functionReturnType = __kk_kcallable_get_return_type(function)
        let propertyReturnType = __kk_kcallable_get_return_type(property)
        let constructorReturnType = __kk_kcallable_get_return_type(constructor)
        #expect(runtimeObjectTypeID(rawValue: functionReturnType) == kTypeRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: propertyReturnType) == kTypeRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: constructorReturnType) == kTypeRuntimeTypeID)
        #expect(__kk_ktype_classifier(functionReturnType) != runtimeNullSentinelInt)
        #expect(runtimeRenderAnyForPrint(functionReturnType) == "kotlin.String")
        #expect(runtimeRenderAnyForPrint(propertyReturnType) == "kotlin.Int")
        #expect(runtimeRenderAnyForPrint(constructorReturnType) == "Sample")

        let taggedFunction = kk_callable_ref_tag_kfunction(
            function, functionName, makeRuntimeString("kotlin.String"), 0, 0
        )
        let taggedProperty = kk_callable_ref_tag_kproperty(
            property, propertyName, makeRuntimeString("kotlin.Int"), 0
        )
        #expect(runtimeObjectTypeID(rawValue: __kk_kcallable_get_return_type(taggedFunction)) == kTypeRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: __kk_kcallable_get_return_type(taggedProperty)) == kTypeRuntimeTypeID)
    }

    @Test func reflectionParentRegistrationPreservesExistingEdgesAndIsIdempotent() {
        let extraParent = runtimeStableNominalTypeID(fqName: "sample.ExtraReflectionParent")
        runtimeStorage.withMetadataLock { state in
            state.typeParents[kClassRuntimeTypeID] = [extraParent, kClassifierRuntimeTypeID]
        }
        registerReflectionRuntimeTypeMetadata()
        let parents = runtimeStorage.withMetadataLock { $0.typeParents }
        #expect(parents[kClassRuntimeTypeID]?.isSuperset(of: [extraParent, kClassifierRuntimeTypeID, kAnnotatedElementRuntimeTypeID, kDeclarationContainerRuntimeTypeID]) == true)
        #expect(parents[kFunctionRuntimeTypeID]?.contains(kCallableRuntimeTypeID) == true)
        registerReflectionRuntimeTypeMetadata()
        #expect(runtimeStorage.withMetadataLock { $0.typeParents } == parents)
    }

    @Test func typeReflectionBoxesCarryTheirDeclaredNominalTypes() {
        registerReflectionRuntimeTypeMetadata()

        let ktype = kk_typeof(71002, makeRuntimeString("Sample"), 0, 0)
        let projection = __kk_ktypeprojection_create(ktype, 2)
        let parameter = __kk_kparameter_create(
            0, makeRuntimeString("value"), makeRuntimeString("kotlin.Int"), 0, 2
        )

        #expect(runtimeObjectTypeID(rawValue: ktype) == kTypeRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: projection) == kTypeProjectionRuntimeTypeID)
        #expect(runtimeObjectTypeID(rawValue: parameter) == kParameterRuntimeTypeID)
        #expect(kk_op_is(ktype, nominalToken(kClassifierRuntimeTypeID)) == 1)
        #expect(kk_op_is(ktype, nominalToken(kTypeRuntimeTypeID)) == 1)
    }
}
