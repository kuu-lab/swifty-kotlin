@testable import Runtime
import Foundation
import Testing

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin
#endif

private func makeRuntimeString(_ value: String) -> Int {
    value.withCString { cstr in
        cstr.withMemoryRebound(to: UInt8.self, capacity: max(1, value.utf8.count)) { ptr in
            Int(bitPattern: kk_string_from_utf8(ptr, Int32(value.utf8.count)))
        }
    }
}

private func kk_println_any(_ value: Int) {
    __kk_print_raw(makeRuntimeString(runtimeRenderAnyForPrint(value) + "\n"))
}

private func kk_println_any(_ value: UnsafeMutableRawPointer?) {
    kk_println_any(Int(bitPattern: value))
}

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeKTypeReflectionTests {

    private func registerKClassMetadata(typeToken: Int, qualifiedName: String, simpleName: String) {
        let qualifiedNameRaw = makeRuntimeString(qualifiedName)
        let simpleNameRaw = makeRuntimeString(simpleName)
        let result = __kk_kclass_register_metadata(typeToken, qualifiedNameRaw, simpleNameRaw, 0, 0, -1, -1, 0)
        #expect(result == 0)
    }

    private func makeKClassHandle(name: String, typeToken: Int) -> Int {
        let simpleName = name.split(separator: ".").last.map(String.init) ?? name
        registerKClassMetadata(typeToken: typeToken, qualifiedName: name, simpleName: simpleName)
        return __kk_kclass_create(typeToken, 0)
    }

    private func makeKTypeProjectionHandle(type: Int, variance: Int = 2) -> Int {
        __kk_ktypeprojection_create(type, variance)
    }

    private func makeKTypeHandle(
        name: String,
        typeToken: Int,
        arguments: [Int] = [],
        isNullable: Bool = false
    ) -> Int {
        _ = makeKClassHandle(name: name, typeToken: typeToken)
        let argsRaw: Int
        if arguments.isEmpty {
            argsRaw = 0
        } else {
            let array = kk_array_new(arguments.count)
            var thrown = 0
            for (index, argument) in arguments.enumerated() {
                _ = kk_array_set(array, index, argument, &thrown)
                #expect(thrown == 0)
            }
            argsRaw = kk_list_of(array, arguments.count)
        }
        return kk_typeof(typeToken, 0, argsRaw, isNullable ? 1 : 0)
    }

    @Test func ktypeAccessorsRoundTripBasicTypes() {
        let stringType = makeKTypeHandle(name: "kotlin.String", typeToken: 2)
        let nullableIntType = makeKTypeHandle(name: "kotlin.Int", typeToken: 3, isNullable: true)

        #expect(__kk_ktype_isMarkedNullable(stringType) == 0)
        #expect(__kk_ktype_isMarkedNullable(nullableIntType) == 1)

        let stringClassifier = __kk_ktype_classifier(stringType)
        #expect(stringClassifier != runtimeNullSentinelInt)
        #expect(runtimeListBox(from: __kk_ktype_arguments(stringType))?.elements.count == 0)
    }

    @Test func ktypeEqualityAndHashCodeAreStructural() {
        let firstLong = makeKTypeHandle(name: "kotlin.Long", typeToken: 102)
        let secondLong = makeKTypeHandle(name: "kotlin.Long", typeToken: 102)
        let firstList = makeKTypeHandle(
            name: "kotlin.collections.List",
            typeToken: 103,
            arguments: [__kk_ktypeprojection_create(firstLong, 2)]
        )
        let secondList = makeKTypeHandle(
            name: "kotlin.collections.List",
            typeToken: 103,
            arguments: [__kk_ktypeprojection_create(secondLong, 2)]
        )
        let nullableLong = makeKTypeHandle(name: "kotlin.Long", typeToken: 102, isNullable: true)

        #expect(firstLong != secondLong)
        #expect(kk_structural_eq(firstLong, secondLong) == 1)
        #expect(kk_any_hashCode(firstLong, 0) == kk_any_hashCode(secondLong, 0))
        #expect(kk_structural_eq(firstList, secondList) == 1)
        #expect(kk_any_hashCode(firstList, 0) == kk_any_hashCode(secondList, 0))
        #expect(kk_structural_eq(firstLong, nullableLong) == 0)
        #expect(kk_any_hashCode(firstLong, 0) != firstLong)
    }

    @Test func ktypeProjectionRenderingKeepsStarAndVarianceSemantics() {
        func render(_ variance: RuntimeKVariance?, type: Int) -> String {
            runtimeKTypeProjectionToString(RuntimeKTypeProjectionBox(typeRaw: type, variance: variance))
        }
        let typeRaw = makeKTypeHandle(name: "kotlin.String", typeToken: 1024, isNullable: true)
        #expect(render(nil, type: typeRaw) == "*")
        #expect(render(.invariant, type: typeRaw) == "kotlin.String?")
        #expect(render(.in, type: typeRaw) == "in kotlin.String?")
        #expect(render(.out, type: typeRaw) == "out kotlin.String?")
        for missing in [0, runtimeNullSentinelInt] {
            #expect(render(nil, type: missing) == "*")
            #expect(render(.invariant, type: missing) == "kotlin.Any")
            #expect(render(.in, type: missing) == "in kotlin.Any")
            #expect(render(.out, type: missing) == "out kotlin.Any")
        }
    }

    @Test func ktypeToStringRendersGenericArgumentsAndNullability() {
        let stringType = makeKTypeHandle(name: "kotlin.String", typeToken: 10)
        let nullableStringType = makeKTypeHandle(name: "kotlin.String", typeToken: 11, isNullable: true)
        let listType = makeKTypeHandle(
            name: "kotlin.collections.List",
            typeToken: 12,
            arguments: [makeKTypeProjectionHandle(type: stringType)]
        )
        let arrayType = makeKTypeHandle(
            name: "kotlin.Array",
            typeToken: 13,
            arguments: [makeKTypeProjectionHandle(type: stringType)]
        )
        let nestedType = makeKTypeHandle(
            name: "kotlin.collections.Map",
            typeToken: 14,
            arguments: [
                makeKTypeProjectionHandle(type: stringType),
                makeKTypeProjectionHandle(
                    type: makeKTypeHandle(
                        name: "kotlin.collections.List",
                        typeToken: 15,
                        arguments: [makeKTypeProjectionHandle(type: nullableStringType)]
                    )
                ),
            ]
        )

        #expect(runtimeRenderAnyForPrint(stringType) == "kotlin.String")
        #expect(runtimeRenderAnyForPrint(nullableStringType) == "kotlin.String?")
        #expect(runtimeRenderAnyForPrint(listType) == "kotlin.collections.List<kotlin.String>")
        #expect(runtimeRenderAnyForPrint(arrayType) == "kotlin.Array<kotlin.String>")
        #expect(
            runtimeRenderAnyForPrint(nestedType)
                == "kotlin.collections.Map<kotlin.String, kotlin.collections.List<kotlin.String?>>"
        )
    }

    @Test func ktypeArgumentsExposeKTypeProjectionsAndStar() {
        let elementType = makeKTypeHandle(name: "kotlin.Int", typeToken: 20)
        let projection = __kk_ktypeprojection_create(elementType, 2)
        let starProjection = __kk_ktypeprojection_create(0, -1)
        let arrayType = makeKTypeHandle(name: "kotlin.Array", typeToken: 21, arguments: [projection])

        #expect(runtimeRenderAnyForPrint(projection) == "kotlin.Int")
        #expect(runtimeRenderAnyForPrint(starProjection) == "*")

        let argumentsRaw = __kk_ktype_arguments(arrayType)
        let arguments = runtimeListBox(from: argumentsRaw)
        #expect(arguments?.elements.count == 1)
        #expect(arguments?.elements.first == projection)
        #expect(runtimeRenderAnyForPrint(arrayType) == "kotlin.Array<kotlin.Int>")
        #expect(capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: argumentsRaw)) } == "[kotlin.Int]")
    }

    @Test func ktypeBoxesRegisterSourceBackedPropertyGetters() throws {
        let elementType = makeKTypeHandle(name: "kotlin.Int", typeToken: 30)
        let projection = __kk_ktypeprojection_create(elementType, 2)
        let listType = makeKTypeHandle(
            name: "kotlin.collections.List",
            typeToken: 31,
            arguments: [projection]
        )
        let interfaceTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.reflect.KType"))
        let getterType = (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self

        let argumentsGetterRaw = kk_itable_lookup_dynamic(listType, interfaceTypeID, 0)
        let classifierGetterRaw = kk_itable_lookup_dynamic(listType, interfaceTypeID, 1)
        let nullableGetterRaw = kk_itable_lookup_dynamic(listType, interfaceTypeID, 2)
        #expect(argumentsGetterRaw != 0)
        #expect(classifierGetterRaw != 0)
        #expect(nullableGetterRaw != 0)

        let argumentsGetter = unsafeBitCast(argumentsGetterRaw, to: getterType)
        let classifierGetter = unsafeBitCast(classifierGetterRaw, to: getterType)
        let nullableGetter = unsafeBitCast(nullableGetterRaw, to: getterType)
        var thrown = 0
        let argumentsRaw = argumentsGetter(listType, &thrown)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: argumentsRaw)?.elements == [projection])
        #expect(classifierGetter(listType, &thrown) == __kk_ktype_classifier(listType))
        #expect(nullableGetter(listType, &thrown) == 0)
        #expect(thrown == 0)
    }

    /// KUU-3895: unknown-token (base 0) KType boxes carry their own Kotlin
    /// type name — Kotlin `Nothing` renders `kotlin.Nothing` while its
    /// classifier hint is `java.lang.Void` (`Nothing::class` is `Void::class`)
    /// — and token-0 KClass boxes stay interned per name hint instead of
    /// collapsing into whichever registered first.
    @Test func unknownTokenKTypesKeepDistinctNameHints() {
        // The Nothing class metadata registers under token 0 (its real token);
        // token-0 KType boxes must not inherit its `java.lang.Void` rendering.
        registerKClassMetadata(
            typeToken: 0,
            qualifiedName: "java.lang.Void",
            simpleName: "Void"
        )

        let nothingType = kk_typeof(0, makeRuntimeString("java.lang.Void"), 0, 0)
        let nullableNothingType = kk_typeof(0, makeRuntimeString("kotlin.Nothing"), 0, 1)
        let otherUnknownType = kk_typeof(0, makeRuntimeString("com.example.Unresolved"), 0, 0)

        #expect(runtimeRenderAnyForPrint(nothingType) == "kotlin.Nothing")
        #expect(runtimeRenderAnyForPrint(nullableNothingType) == "kotlin.Nothing?")
        #expect(runtimeRenderAnyForPrint(otherUnknownType) == "com.example.Unresolved")

        let voidClass = __kk_kclass_create(0, makeRuntimeString("java.lang.Void"))
        let kotlinNothingClass = __kk_kclass_create(0, makeRuntimeString("kotlin.Nothing"))
        let unresolvedClass = __kk_kclass_create(0, makeRuntimeString("com.example.Unresolved"))
        #expect(voidClass != kotlinNothingClass)
        #expect(voidClass != unresolvedClass)
        #expect(kotlinNothingClass != unresolvedClass)
        #expect(__kk_kclass_create(0, makeRuntimeString("java.lang.Void")) == voidClass)
    }

    @Test func invalidHandlesReturnSentinels() {
        #expect(__kk_ktype_classifier(123_456) == runtimeNullSentinelInt)
        #expect(runtimeListBox(from: __kk_ktype_arguments(123_456))?.elements.count == 0)
        #expect(__kk_ktype_isMarkedNullable(123_456) == 0)
    }

    /// KUU-4022: the reified slot's copy helper must keep classifier and
    /// arguments while applying the use site's nullability, and each call
    /// must hand out a fresh box (KType `===` is observable).
    @Test func ktypeWithNullabilityCopiesStructureWithFreshIdentity() {
        let stringType = makeKTypeHandle(name: "kotlin.String", typeToken: 40)
        let listType = makeKTypeHandle(
            name: "kotlin.collections.List",
            typeToken: 41,
            arguments: [__kk_ktypeprojection_create(stringType, 2)]
        )

        let copied = __kk_ktype_with_nullability(listType, 0)
        #expect(copied != listType)
        #expect(kk_structural_eq(copied, listType) == 1)
        #expect(kk_any_hashCode(copied, 0) == kk_any_hashCode(listType, 0))
        #expect(__kk_ktype_isMarkedNullable(copied) == 0)
        #expect(runtimeListBox(from: __kk_ktype_arguments(copied))?.elements.count == 1)

        let nullable = __kk_ktype_with_nullability(listType, 1)
        #expect(__kk_ktype_isMarkedNullable(nullable) == 1)
        #expect(kk_structural_eq(nullable, listType) == 0)

        let preserved = __kk_ktype_with_nullability(nullable, -1)
        #expect(__kk_ktype_isMarkedNullable(preserved) == 1)
        #expect(kk_structural_eq(preserved, nullable) == 1)
    }

    /// KUU-4022: a captured KType box derives the same interned
    /// `__kk_array_component_type` descriptor the compile-time descriptor
    /// path produced — nominal classifiers map to `(token, 0)` while
    /// `kotlin.Array` recurses into its element projection; `in`/`star`
    /// collapse to `Any`, and a `KTypeParameter` resolves to its bound.
    @Test func ktypeComponentDescriptorMatchesInternedDescriptors() {
        let stringType = makeKTypeHandle(name: "kotlin.String", typeToken: Int(RuntimeTypeTokenEncoding.stringBase))
        let arrayToken = Int(
            RuntimeTypeTokenEncoding.nominalBase
                | (Int64(runtimeStableNominalTypeID(fqName: "kotlin.Array"))
                    << RuntimeTypeTokenEncoding.payloadShift)
        )
        let arrayOfString = makeKTypeHandle(
            name: "kotlin.Array",
            typeToken: arrayToken,
            arguments: [__kk_ktypeprojection_create(stringType, 2)]
        )
        let arrayOfStar = makeKTypeHandle(
            name: "kotlin.Array",
            typeToken: arrayToken,
            arguments: [__kk_ktypeprojection_create(0, -1)]
        )

        let anyDescriptor = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.anyBase), 0)
        let stringDescriptor = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.stringBase), 0)

        #expect(__kk_ktype_component_descriptor(stringType) == stringDescriptor)
        #expect(
            __kk_ktype_component_descriptor(arrayOfString)
                == __kk_array_component_type(arrayToken, stringDescriptor)
        )
        #expect(
            __kk_ktype_component_descriptor(arrayOfStar)
                == __kk_array_component_type(arrayToken, anyDescriptor)
        )
        #expect(__kk_ktype_component_descriptor(123_456) == 0)
    }
}

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeKClassStringTests {
    private func checkRenderers(_ raw: Int, expected: String) {
        #expect(runtimeElementToString(raw) == expected)
        #expect(runtimeRenderAnyForPrint(raw) == expected)
        #expect(extractString(from: kk_any_to_string(raw, 0)) == expected)
        let list = registerRuntimeObject(RuntimeListBox(elements: [raw]))
        #expect(runtimeElementToString(list) == "[\(expected)]")
        #expect(runtimeRenderAnyForPrint(list) == "[\(expected)]")
    }

    @Test func nameHintRendersUnregisteredClass() {
        let raw = __kk_kclass_create(0x1080_0000, runtimeMakeStringRaw("Annotated"))
        checkRenderers(raw, expected: "class Annotated")
    }

    @Test func metadataQualifiedNameTakesPrecedenceOverSimpleHint() {
        let token = 0x1080_0200
        _ = __kk_kclass_register_metadata(
            token, runtimeMakeStringRaw("sample.Annotated"),
            runtimeMakeStringRaw("Annotated"), 0, 0, 0, 0, 0
        )
        let raw = __kk_kclass_create(token, runtimeMakeStringRaw("Annotated"))
        checkRenderers(raw, expected: "class sample.Annotated")
    }

    @Test func nestedDisplayNamePreservesReflectionNames() {
        let token = 0x1262_0200
        _ = __kk_kclass_register_metadata(
            token, runtimeMakeStringRaw("Sample.lower.nested"),
            runtimeMakeStringRaw("nested"), 0, 0, 0, 0, 0
        )
        let raw = __kk_kclass_create(token, runtimeMakeStringRaw("nested"))
        _ = __kk_kclass_register_display_name(token, runtimeMakeStringRaw("Sample.lower$nested"))
        checkRenderers(raw, expected: "class Sample.lower$nested")
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_kclass_qualified_name(raw))) == "Sample.lower.nested")
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_kclass_simple_name(raw))) == "nested")
    }

    @Test func displayAndCastNamesAreIndependentAndIgnoreNullInputs() {
        let token = 0x1262_0400
        let nullableToken = token | Int(RuntimeTypeTokenEncoding.nullableBit)
        _ = __kk_kclass_register_metadata(
            token, runtimeMakeStringRaw("sample.Outer.Nested"),
            runtimeMakeStringRaw("Nested"), 0, 0, 0, 0, 0
        )
        let raw = __kk_kclass_create(token, runtimeMakeStringRaw("Nested"))
        #expect(__kk_kclass_register_display_name(token, runtimeMakeStringRaw("sample.Outer$Nested")) == 0)
        #expect(__kk_kclass_register_cast_name(nullableToken, runtimeMakeStringRaw("sample.Cast$Nested")) == 0)
        #expect(runtimeKClassMetadataRegistry.classCastName(typeToken: token) == "sample.Cast$Nested")
        #expect(runtimeKClassMetadataRegistry.classCastName(typeToken: nullableToken) == "sample.Cast$Nested")
        #expect(__kk_kclass_register_display_name(token, 0) == 0)
        #expect(__kk_kclass_register_cast_name(token, runtimeNullSentinelInt) == 0)
        #expect(runtimeKClassMetadataRegistry.classCastName(typeToken: token) == "sample.Cast$Nested")
        checkRenderers(raw, expected: "class sample.Outer$Nested")
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_kclass_qualified_name(raw))) == "sample.Outer.Nested")
    }

    @Test func fixedTokenNamesKeepRegisteredUTF8Strings() {
        let function = Int(RuntimeTypeTokenEncoding.functionBase | (7 << RuntimeTypeTokenEncoding.payloadShift))
        let suspended = function | (0x100 << RuntimeTypeTokenEncoding.payloadShift)
        let cases: [(Int, String, String)] = [
            (Int(RuntimeTypeTokenEncoding.intBase), "Int", "kotlin.Int"),
            (function, "Function7", "kotlin.Function7"),
            (suspended, "SuspendFunction7", "kotlin.coroutines.intrinsics.SuspendFunction7"),
            (0, "Unknown", "Unknown"),
        ]
        for (token, simple, qualified) in cases {
            for (raw, expected) in [
                (__kk_type_token_simple_name(token, 0), simple),
                (__kk_type_token_qualified_name(token, 0), qualified),
            ] {
                #expect(runtimeStringFromRaw(raw) == expected)
                #expect(kk_char_sequence_length(raw) == expected.utf16.count)
            }
        }
    }

    @Test func metadataStringsAndNestedSupertypeArgumentsKeepExactOrder() throws {
        let token = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: "test.MetadataStrings"))
        let name = runtimeMakeStringRaw("test.MetadataStrings")
        let short = runtimeMakeStringRaw("MetadataStrings")
        let empty = runtimeMakeStringRaw("")
        let wrong = registerRuntimeObject(RuntimeListBox(elements: []))
        let supertype = runtimeMakeUTF8StringRaw("例.親<例.甲,例.乙>|例.第二")
        let visibility = runtimeMakeUTF8StringRaw("INTERNAL")
        let cases: [(Int, Int, [String], String)] = [
            (0, 0, [], "PUBLIC"),
            (runtimeNullSentinelInt, runtimeNullSentinelInt, [], "PUBLIC"),
            (empty, empty, [], ""),
            (wrong, wrong, [], "PUBLIC"),
            (supertype, visibility, ["例.親<例.甲,例.乙>", "例.第二"], "INTERNAL"),
        ]
        for (sup, vis, expected, expectedVisibility) in cases {
            _ = __kk_kclass_register_metadata_v2(token, name, short, sup, 0, 0, 0, 0, vis, 0)
            let metadata = try #require(runtimeKClassMetadataRegistry.lookup(typeToken: token))
            #expect(metadata.supertypeDisplayNames == expected)
            #expect(metadata.visibility == expectedVisibility)
        }

        let klass = __kk_kclass_create(token, 0)
        let supertypes = try #require(resolveRuntimeHandle(__kk_kclass_supertypes(klass), as: RuntimeListBox.self))
        try #require(supertypes.elements.count == 2)
        let types = try supertypes.elements.map { raw in
            try #require(resolveRuntimeHandle(raw, as: RuntimeKTypeBox.self))
        }
        #expect(types.map { runtimeStringFromRaw($0.typeNameRaw) } == ["例.親", "例.第二"])
        let arguments = try types[0].argumentRaws.map { raw in
            let projection = try #require(resolveRuntimeHandle(raw, as: RuntimeKTypeProjectionBox.self))
            #expect(projection.variance == .invariant)
            return try #require(resolveRuntimeHandle(projection.typeRaw, as: RuntimeKTypeBox.self))
        }
        #expect(arguments.map { runtimeStringFromRaw($0.typeNameRaw) } == ["例.甲", "例.乙"])
        #expect(types[1].argumentRaws.isEmpty)
    }

    @Test func builtinClassUsesQualifiedName() {
        checkRenderers(__kk_kclass_create(15, 0), expected: "class kotlin.Unit")
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeLateinitExceptionTests {
    @Test func lateinitIsInitializedReturnsRawBoolean() {
        #expect(kk_lateinit_is_initialized(runtimeNullSentinelInt) == 0)
        #expect(kk_lateinit_is_initialized(42) == 1)
    }

    @Test func lateinitGetOrThrowReturnsInitializedValue() {
        var thrown = 0
        let initialized = kk_box_int(42)

        let result = kk_lateinit_get_or_throw(
            initialized,
            makeRuntimeString("name"),
            &thrown
        )

        #expect(result == initialized)
        #expect(thrown == 0)
    }

    @Test func lateinitGetOrThrowCreatesTypedException() throws {
        var thrown = 0

        let result = kk_lateinit_get_or_throw(
            runtimeNullSentinelInt,
            makeRuntimeString("name"),
            &thrown
        )

        #expect(result == runtimeNullSentinelInt)
        #expect(thrown != 0)

        let ptr = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let throwable = try #require(tryCast(ptr, to: RuntimeThrowableBox.self))

        #expect(throwable.message == "lateinit property name has not been initialized")
        #expect(
            runtimeThrowableBoxHasExactType(
                throwable,
                RuntimeUninitializedPropertyAccessExceptionBox.self
            )
        )
    }

    @Test func lateinitExceptionPrintlnIncludesExceptionName() {
        var thrown = 0
        _ = kk_lateinit_get_or_throw(
            runtimeNullSentinelInt,
            makeRuntimeString("name"),
            &thrown
        )

        let rendered = capturePrintln {
            kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown))
        }

        // Kotlin renders a Throwable as "<qualified class name>: <message>", so a
        // stdlib exception keeps its `kotlin.` package prefix (verified against
        // kotlinc by Tests/SharedFixtures/Kotlin/lateinit_exception_println.kt).
        #expect(
            rendered
                == "kotlin.UninitializedPropertyAccessException: lateinit property name has not been initialized"
        )
    }

    @Test func lateinitExceptionMatchesExceptionHierarchyTokens() {
        var thrown = 0
        _ = kk_lateinit_get_or_throw(
            runtimeNullSentinelInt,
            makeRuntimeString("name"),
            &thrown
        )

        #expect(
            kk_op_is(thrown, nominalTypeToken(for: "kotlin.UninitializedPropertyAccessException")) == 1
        )
        #expect(
            kk_op_is(thrown, nominalTypeToken(for: "kotlin.RuntimeException")) == 1
        )
        #expect(
            kk_op_is(thrown, nominalTypeToken(for: "kotlin.Exception")) == 1
        )
        #expect(
            kk_op_is(thrown, nominalTypeToken(for: "kotlin.Throwable")) == 1
        )
    }
}
