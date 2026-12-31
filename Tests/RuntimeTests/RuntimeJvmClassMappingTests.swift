@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeJvmClassMappingTests {
    @Test func nominalTokenEncodingPreservesBitsAndLegacyWordTruncation() {
        let payloadMask = (UInt64(1) << 55) - 1
        let ids: [Int64] = [
            0, 1, -1, Int64.min, Int64.max,
            (1 << 54) - 1, 1 << 54, (1 << 55) - 1, 1 << 55, (1 << 55) + 1,
            runtimeStableNominalTypeID(fqName: "kotlin.CharSequence"),
        ]
        for id in ids {
            // Independent unsigned form formerly used by Throwable.
            let oldBits = ((UInt64(bitPattern: id) & payloadMask) << 9) | 6
            let newBits = runtimeNominalTypeTokenBits(id)
            #expect(UInt64(bitPattern: newBits) == oldBits)
            #expect(runtimeNominalTypeToken(id) == Int(truncatingIfNeeded: oldBits))
            #expect(Int32(truncatingIfNeeded: newBits) == Int32(truncatingIfNeeded: oldBits))
        }

        // The signed Int64 consumers must preserve the top payload bit before
        // any native-word truncation performed at the Int ABI boundary.
        #expect(runtimeNominalTypeTokenBits(1 << 54) == Int64.min + 6)
        #expect(runtimeNominalTypeTokenBits((1 << 55) - 1) == -506)
        #expect(runtimeNominalTypeTokenBits(1 << 55) == 6)

        let charSequenceID = runtimeStableNominalTypeID(fqName: "kotlin.CharSequence")
        #expect(runtimeNominalTypeTokenBits(charSequenceID) == ((charSequenceID << 9) | 6))
    }

    @Test func arrayAndAnnotationStringExportsKeepTheirRegisteredText() {
        let array = kk_array_new(2)
        let stringRaw = runtimeMakeStringRaw("a\u{0000}b")
        let intClass = __kk_kclass_create(Int(RuntimeTypeTokenEncoding.intBase), 0)
        let stringClass = __kk_kclass_create(Int(RuntimeTypeTokenEncoding.stringBase), 0)
        var thrown = 0
        _ = kk_array_set(array, 0, stringRaw, &thrown)
        _ = kk_array_set(array, 1, intClass, &thrown)
        #expect(thrown == 0)
        let annotationText = __kk_annotation_proxy_array_to_string(array)
        #expect(extractString(from: annotationText) == "{\"a\u{0000}b\", int.class}")
        #expect(extractString(from: __kk_annotation_proxy_array_to_string(kk_array_new(0))) == "{}")
        #expect(extractString(from: __kk_annotation_proxy_kclass_to_string(intClass)) == "int.class")
        #expect(extractString(from: __kk_annotation_proxy_kclass_to_string(stringClass)) == "java.lang.String.class")
        #expect(extractString(from: __kk_annotation_jvm_class_tostring(intClass)) == "int")
        #expect(extractString(from: __kk_annotation_jvm_class_tostring(stringClass)) == "class java.lang.String")
        #expect(extractString(from: __kk_array_contentDeepToString(kk_array_new(0))) == "[]")
        for raw in [0, runtimeNullSentinelInt] {
            #expect(extractString(from: __kk_annotation_proxy_array_to_string(raw)) == "null")
            #expect(extractString(from: __kk_annotation_proxy_kclass_to_string(raw)) == "null")
            #expect(extractString(from: __kk_annotation_jvm_class_tostring(raw)) == "null")
            #expect(extractString(from: __kk_array_contentDeepToString(raw)) == "null")
        }
    }

    @Test func primitiveRoundTripAndIdentity() {
        for token in [3, 4, 11, 12, 13, 14, 16, 17] {
            let kclass = __kk_kclass_create(token, 0)
            let javaClass = __kk_kclass_java_primitive_type(kclass)
            #expect(javaClass != runtimeNullSentinelInt)
            #expect(runtimeObjectTypeID(rawValue: javaClass) == runtimeStableNominalTypeID(fqName: "java.lang.Class"))
            #expect(__kk_class_kotlin(javaClass) == kclass)
            #expect(__kk_kclass_java_primitive_type(kclass) == javaClass)
        }
    }

    @Test func signedPrimitiveClassEntryPointsPreserveNamesAndCacheDomains() {
        let rows: [(Int64, String, String)] = [
            (RuntimeTypeTokenEncoding.booleanBase, "boolean", "java.lang.Boolean"),
            (RuntimeTypeTokenEncoding.byteBase, "byte", "java.lang.Byte"),
            (RuntimeTypeTokenEncoding.shortBase, "short", "java.lang.Short"),
            (RuntimeTypeTokenEncoding.intBase, "int", "java.lang.Integer"),
            (RuntimeTypeTokenEncoding.longBase, "long", "java.lang.Long"),
            (RuntimeTypeTokenEncoding.charBase, "char", "java.lang.Character"),
            (RuntimeTypeTokenEncoding.floatBase, "float", "java.lang.Float"),
            (RuntimeTypeTokenEncoding.doubleBase, "double", "java.lang.Double"),
        ]
        func canonicalName(_ handle: Int) -> String? {
            let raw = __kk_class_canonical_name(handle)
            return raw == runtimeNullSentinelInt
                ? nil : extractString(from: UnsafeMutableRawPointer(bitPattern: raw))
        }
        for (base, name, wrapper) in rows {
            let klass = __kk_kclass_create(Int(base), 0)
            let primitive = __kk_kclass_java_class(klass)
            let object = __kk_kclass_java_object_type(klass)
            #expect(primitive == __kk_kclass_java_primitive_type(klass))
            #expect(object != primitive)
            #expect(__kk_kclass_java_object_type(klass) == object)
            #expect(canonicalName(primitive) == name)
            #expect(canonicalName(object) == wrapper)
            #expect(__kk_class_kotlin(primitive) == klass)
            #expect(__kk_class_kotlin(object) == klass)
            let override = registerRuntimeObject(RuntimeJavaClassBox(
                typeToken: Int(base), canonicalNameOverride: "sample.Override"
            ))
            #expect(canonicalName(override) == "sample.Override")
        }

        for (base, name) in [
            (RuntimeTypeTokenEncoding.uintBase, "kotlin.UInt"),
            (RuntimeTypeTokenEncoding.ulongBase, "kotlin.ULong"),
            (RuntimeTypeTokenEncoding.ubyteBase, "kotlin.UByte"),
            (RuntimeTypeTokenEncoding.ushortBase, "kotlin.UShort"),
            (RuntimeTypeTokenEncoding.anyBase, "java.lang.Object"),
            (RuntimeTypeTokenEncoding.stringBase, "java.lang.String"),
            (RuntimeTypeTokenEncoding.unitBase, "kotlin.Unit"),
        ] {
            let klass = __kk_kclass_create(Int(base), 0)
            let javaClass = __kk_kclass_java_class(klass)
            #expect(__kk_kclass_java_object_type(klass) == javaClass)
            #expect(__kk_kclass_java_primitive_type(klass) == runtimeNullSentinelInt)
            #expect(canonicalName(javaClass) == name)
        }
        let unknown = __kk_kclass_create(0x123406, 0)
        #expect(canonicalName(__kk_kclass_java_class(unknown)) == nil)
        #expect(__kk_kclass_java_primitive_type(unknown) == runtimeNullSentinelInt)
        let nothing = __kk_kclass_create(Int(RuntimeTypeTokenEncoding.nullBase), 0)
        let void = __kk_kclass_java_primitive_type(nothing)
        let boxedVoid = __kk_kclass_java_object_type(nothing)
        #expect(void != boxedVoid)
        #expect(canonicalName(void) == "void")
        #expect(canonicalName(boxedVoid) == "java.lang.Void")
    }

    @Test func nonPrimitiveTypesReturnNull() {
        for token in [1, 2, 7, 8, 9, 10, 15, 18, 0x123406] {
            #expect(__kk_kclass_java_primitive_type(__kk_kclass_create(token, 0)) == runtimeNullSentinelInt)
        }
    }

    @Test func nothingMapsToJvmVoid() {
        let kclass = __kk_kclass_create(0, runtimeMakeStringRaw("java.lang.Void"))
        let javaClass = __kk_kclass_java_primitive_type(kclass)
        #expect(javaClass != runtimeNullSentinelInt)
        #expect(__kk_class_kotlin(javaClass) == kclass)
    }

    @Test func javaObjectTypeUsesPrimitiveWrappersAndIsInterned() {
        let cases: [(Int, String)] = [
            (Int(RuntimeTypeTokenEncoding.booleanBase), "java.lang.Boolean"),
            (Int(RuntimeTypeTokenEncoding.byteBase), "java.lang.Byte"),
            (Int(RuntimeTypeTokenEncoding.shortBase), "java.lang.Short"),
            (Int(RuntimeTypeTokenEncoding.intBase), "java.lang.Integer"),
            (Int(RuntimeTypeTokenEncoding.longBase), "java.lang.Long"),
            (Int(RuntimeTypeTokenEncoding.charBase), "java.lang.Character"),
            (Int(RuntimeTypeTokenEncoding.floatBase), "java.lang.Float"),
            (Int(RuntimeTypeTokenEncoding.doubleBase), "java.lang.Double"),
        ]
        for (token, expectedName) in cases {
            let kclass = __kk_kclass_create(token, 0)
            let javaClass = __kk_kclass_java_object_type(kclass)
            #expect(javaClass != __kk_kclass_java_class(kclass))
            #expect(__kk_kclass_java_object_type(kclass) == javaClass)
            #expect(__kk_class_kotlin(javaClass) == kclass)
            #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_java_class_get_name(javaClass))) == expectedName)
            #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_class_canonical_name(javaClass))) == expectedName)
            #expect(runtimeJavaClassToStringText(javaClass) == "class \(expectedName)")
        }
    }

    @Test func javaObjectTypePreservesReferenceClassHandle() {
        let kclass = __kk_kclass_create(Int(RuntimeTypeTokenEncoding.stringBase), 0)
        #expect(__kk_kclass_java_object_type(kclass) == __kk_kclass_java_class(kclass))
    }

    @Test func nothingJavaObjectTypeUsesJavaVoidClass() {
        let kclass = __kk_kclass_create(0, runtimeMakeStringRaw("kotlin.Nothing"))
        let javaClass = __kk_kclass_java_object_type(kclass)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_class_canonical_name(javaClass))) == "java.lang.Void")
        #expect(__kk_class_kotlin(javaClass) == kclass)
    }

    @Test func objectJavaClassMapsToItsRuntimeClassifier() {
        let value = runtimeMakeStringRaw("value")
        let javaClass = __kk_any_javaClass(value)
        _ = runtimeReleaseObject(value)
        #expect(__kk_class_kotlin(javaClass) == __kk_kclass_create(2, 0))
        #expect(__kk_class_kotlin(__kk_any_javaClass(kk_box_int(42))) == __kk_kclass_create(3, 0))
    }

    @Test func javaClassHandlesShareConcreteCollectionAndArrayTypes() {
        // KUU-3963: javaClass interns per reflected JVM implementation class.
        // `listOf(e1, e2)` is `java.util.Arrays$ArrayList` and `listOf(e)`
        // `java.util.Collections$SingletonList` on the JVM, so `kk_list_of`
        // tags the boxes differently and they must not share a Class handle.
        let twoElementListA = registerRuntimeObject(
            RuntimeListBox(elements: [kk_box_int(1), kk_box_int(2)]),
            typeID: arraysBackedListRuntimeTypeID
        )
        let twoElementListB = registerRuntimeObject(
            RuntimeListBox(elements: [kk_box_int(3), kk_box_int(4)]),
            typeID: arraysBackedListRuntimeTypeID
        )
        let oneElementList = registerRuntimeObject(
            RuntimeListBox(elements: [kk_box_int(5)]),
            typeID: singletonListRuntimeTypeID
        )
        let twoElementListClassA = __kk_any_javaClass(twoElementListA)
        let twoElementListClassB = __kk_any_javaClass(twoElementListB)
        let oneElementListClass = __kk_any_javaClass(oneElementList)
        #expect(twoElementListClassA == twoElementListClassB)
        #expect(twoElementListClassA != oneElementListClass)

        // Generic/mutable list boxes reflect `java.util.ArrayList` at every
        // size (`mutableListOf(1).javaClass == mutableListOf(1, 2).javaClass`
        // on the JVM), so element count does not partition the shared handle.
        let genericOneElementList = registerRuntimeObject(
            RuntimeListBox(elements: [kk_box_int(6)]),
            typeID: listRuntimeTypeID
        )
        let genericTwoElementList = registerRuntimeObject(
            RuntimeListBox(elements: [kk_box_int(7), kk_box_int(8)]),
            typeID: listRuntimeTypeID
        )
        #expect(__kk_any_javaClass(genericOneElementList) == __kk_any_javaClass(genericTwoElementList))

        let arrayTypeID = runtimeStableNominalTypeID(fqName: "kotlin.Array")
        func genericArray(componentToken: Int) -> Int {
            let array = kk_array_new(1)
            _ = kk_array_tag_type(array, Int(truncatingIfNeeded: arrayTypeID))
            let component = __kk_array_component_type(componentToken, 0)
            _ = __kk_array_tag_component(array, component)
            return array
        }
        let stringArrayA = genericArray(componentToken: Int(RuntimeTypeTokenEncoding.stringBase))
        let stringArrayB = genericArray(componentToken: Int(RuntimeTypeTokenEncoding.stringBase))
        let intArray = genericArray(componentToken: Int(RuntimeTypeTokenEncoding.intBase))
        let stringArrayClassA = __kk_any_javaClass(stringArrayA)
        let stringArrayClassB = __kk_any_javaClass(stringArrayB)
        let intArrayClass = __kk_any_javaClass(intArray)
        #expect(stringArrayClassA == stringArrayClassB)
        #expect(stringArrayClassA != intArrayClass)
    }

    @Test func kClassJavaMappingPreservesRepresentedClassifier() {
        let kclass = __kk_kclass_create(0x123406, runtimeMakeStringRaw("test.Sample"))
        let javaClass = __kk_any_javaClass(kclass)

        #expect(runtimeObjectTypeID(rawValue: javaClass) == runtimeStableNominalTypeID(fqName: "java.lang.Class"))
        #expect(__kk_class_kotlin(javaClass) == kclass)
    }

    @Test func javaClassDeclaredConstructorsReturnsRegisteredConstructorWrappers() throws {
        let kclass = __kk_kclass_create(0x123407, runtimeMakeStringRaw("test.Sample"))
        let constructor = __kk_kconstructor_create(
            runtimeMakeStringRaw("<init>"),
            0,
            runtimeMakeStringRaw("test.Sample"),
            0,
            1,
            runtimeMakeStringRaw("PUBLIC"),
            kclass
        )
        let javaClass = __kk_any_javaClass(kclass)
        let constructors = __kk_class_declared_constructors(javaClass)

        let constructorHandles = try #require(runtimeArrayBox(from: constructors)?.elements)
        #expect(constructorHandles.count == 1)
        let constructorHandle = try #require(constructorHandles.first)
        let constructorWrapper = try #require(
            resolveRuntimeHandle(constructorHandle, as: RuntimeJavaConstructorBox.self)
        )
        #expect(constructorWrapper.callableRaw == constructor)
    }

    @Test func javaClassDeclaredConstructorMatchesParameterTypeTokens() {
        let kclass = __kk_kclass_create(0x123408, runtimeMakeStringRaw("test.Sample"))
        let intConstructor = __kk_kconstructor_create(
            runtimeMakeStringRaw("<init>"), 1, runtimeMakeStringRaw("test.Sample"), 0, 0,
            runtimeMakeStringRaw("PUBLIC"), kclass
        )
        let stringConstructor = __kk_kconstructor_create(
            runtimeMakeStringRaw("<init>"), 1, runtimeMakeStringRaw("test.Sample"), 0, 1,
            runtimeMakeStringRaw("PUBLIC"), kclass
        )
        #expect(__kk_kconstructor_set_parameter_type(intConstructor, 0, 3) == 1)
        #expect(__kk_kconstructor_set_parameter_type(stringConstructor, 0, 2) == 1)

        let javaClass = __kk_any_javaClass(kclass)
        let stringClass = __kk_any_javaClass(__kk_kclass_create(2, 0))
        let parameterTypes = RuntimeArrayBox(length: 1)
        parameterTypes[0] = stringClass
        let parameterTypesRaw = registerRuntimeObject(parameterTypes)

        let reflectedConstructor = __kk_class_declared_constructor(javaClass, parameterTypesRaw)
        #expect(
            resolveRuntimeHandle(reflectedConstructor, as: RuntimeJavaConstructorBox.self)?.callableRaw
                == stringConstructor
        )
    }

    @Test func lambdaJavaClassRetainsItsEnclosingFileFacade() {
        let functionPointer = 0x12345
        let className = runtimeMakeStringRaw("LambdaInPackageKt")
        __kk_function_set_enclosing_class(functionPointer, className)

        let functionValue = kk_function_create_0(functionPointer, 0, nil)
        let javaClass = __kk_any_javaClass(functionValue)
        let enclosingClass = __kk_class_get_enclosing_class(javaClass)

        #expect(enclosingClass != runtimeNullSentinelInt)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_java_class_get_name(enclosingClass))) == "LambdaInPackageKt")
        #expect(__kk_class_get_enclosing_class(enclosingClass) == runtimeNullSentinelInt)

        _ = runtimeReleaseObject(javaClass)
        _ = runtimeReleaseObject(enclosingClass)
        _ = runtimeReleaseObject(functionValue)
    }

    @Test func qualifiedNameClassRoutesPreserveCachedIdentityAndLazyNameAllocation() throws {
        let enclosingName = "fixture.EnclosingOwner"
        let declaringName = "fixture.DeclaringOwner"
        let parentName = "fixture.BaseOwner"
        let childName = "fixture.NestedClass"
        let childToken = Int(truncatingIfNeeded: runtimeTypeToken(forQualifiedName: childName))
        runtimeKClassMetadataRegistry.register(typeToken: childToken, entry: RuntimeKClassMetadataEntry(
            qualifiedName: childName, simpleName: "NestedClass",
            supertypeDisplayNames: [parentName], isDataClass: false,
            isSealedClass: false, isValueClass: false, isInterface: false,
            isObject: false, isEnumClass: false, isAbstract: false,
            fieldCount: 0, memberCount: 0, constructorCount: 0,
            isFinal: true, isOpen: false, visibility: "public",
            enclosingClassName: enclosingName, declaringClassName: declaringName
        ))
        let child = runtimeJavaClassHandle(typeToken: childToken, nameHint: runtimeMakeStringRaw(childName))

        func verifyRoute(_ kotlinName: String, javaName: String? = nil,
                         make: () -> Int) throws {
            let token = Int(truncatingIfNeeded: runtimeTypeToken(forQualifiedName: kotlinName))
            let lookupName = runtimeMakeStringRaw(javaName ?? kotlinName)
            let first = make()
            let box = try #require(resolveRuntimeHandle(first, as: RuntimeJavaClassBox.self))
            #expect(box.typeToken == token)
            #expect(runtimeStorage.withMetadataLock { $0.javaClassCache[JavaClassCacheKey(typeToken: token)] } == first)
            #expect(runtimeStringFromRaw(box.nameHint) == kotlinName)
            let registered = runtimeStorage.withGCLock { $0.objectPointers.count }
            for _ in 0..<3 {
                #expect(make() == first)
                #expect(__kk_class_for_name(lookupName) == first)
            }
            // Neither a second reflection lookup nor Class.forName may allocate
            // a throwaway name String on a cache hit.
            #expect(runtimeStorage.withGCLock { $0.objectPointers.count } == registered)
        }

        try verifyRoute(enclosingName) { __kk_class_get_enclosing_class(child) }
        try verifyRoute(declaringName) { __kk_class_get_declaring_class(child) }
        try verifyRoute(parentName) { __kk_class_superclass(child) }
        let newName = "fixture.LookupOnly"
        let newNameRaw = runtimeMakeStringRaw(newName)
        try verifyRoute(newName) { __kk_class_for_name(newNameRaw) }

        // Exercise the real reference-array component descriptor path, not a
        // manually invented JavaClass wrapper.
        let array = kk_array_new(1)
        _ = kk_array_tag_type(array, Int(truncatingIfNeeded: runtimeStableNominalTypeID(fqName: "kotlin.Array")))
        _ = __kk_array_tag_component(array, __kk_array_component_type(Int(RuntimeTypeTokenEncoding.stringBase), 0))
        let arrayClass = __kk_any_javaClass(array)
        #expect(runtimeJavaClassToStringText(arrayClass) == "class [Ljava.lang.String;")
        try verifyRoute("kotlin.String", javaName: "java.lang.String") { __kk_class_component_type(arrayClass) }
        #expect(__kk_class_component_type(child) == runtimeNullSentinelInt)
        #expect(__kk_class_get_enclosing_class(__kk_class_get_enclosing_class(child)) == runtimeNullSentinelInt)
        #expect(__kk_class_get_declaring_class(__kk_class_get_declaring_class(child)) == runtimeNullSentinelInt)
    }

    @Test func javaClassToStringUsesJvmNameAndKeepsKClassRendering() {
        let value = runtimeMakeStringRaw("value")
        let javaClass = __kk_any_javaClass(value)
        _ = runtimeReleaseObject(value)

        #expect(runtimeJavaClassToStringText(javaClass) == "class java.lang.String")
        #expect(runtimeRenderAnyForPrint(javaClass) == "class java.lang.String")
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_class_toString(javaClass))) == "class java.lang.String")
        #expect(runtimeRenderAnyForPrint(__kk_class_kotlin(javaClass)) == "class kotlin.String")
    }

    @Test func javaClassSimpleNameUsesRegisteredDeclarationMetadata() {
        let typeID = runtimeStableNominalTypeID(fqName: "pkg.Direction")
        let typeToken = Int(truncatingIfNeeded: (typeID << RuntimeTypeTokenEncoding.payloadShift)
            | RuntimeTypeTokenEncoding.nominalBase)
        runtimeKClassMetadataRegistry.register(typeToken: typeToken, entry: RuntimeKClassMetadataEntry(
            qualifiedName: "pkg.Direction",
            simpleName: "Direction",
            supertypeDisplayNames: [],
            isDataClass: false,
            isSealedClass: false,
            isValueClass: false,
            isInterface: false,
            isObject: false,
            isEnumClass: true,

            isAbstract: false,
            fieldCount: 0,
            memberCount: 0,
            constructorCount: 0,
            isFinal: true,
            isOpen: false,
            visibility: "public"
        ))
        let javaClass = runtimeJavaClassHandle(
            typeToken: typeToken,
            nameHint: runtimeMakeStringRaw("pkg.Direction")
        )

        let nameRaw = __kk_class_simple_name(javaClass)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: nameRaw)) == "Direction")
    }

    @Test func arrayKClassToStringKeepsKotlinQualifiedName() {
        let name = "kotlin.IntArray"
        let typeToken = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: name))
        let kclass = RuntimeKClassBox(typeToken: typeToken, nameHint: runtimeMakeStringRaw(name))
        #expect(runtimeKClassToString(kclass) == "class kotlin.IntArray")
    }

    @Test func javaClassToStringRecognizesRuntimeCollectionImplementations() {
        let elements = [kk_box_int(1), kk_box_int(7), kk_box_int(53)]
        let set = registerRuntimeObject(RuntimeSetBox(elements: elements))
        // `listOf(e1, e2, e3)` is `java.util.Arrays$ArrayList` on the JVM; the
        // arrays-backed tag carries that reflected identity (KUU-3963).
        let list = registerRuntimeObject(
            RuntimeListBox(elements: elements),
            typeID: arraysBackedListRuntimeTypeID
        )
        // Generic/mutable list boxes are `java.util.ArrayList` at any size.
        let mutableList = registerRuntimeObject(
            RuntimeListBox(elements: [kk_box_int(2)]),
            typeID: mutableListRuntimeTypeID
        )
        let map = registerRuntimeObject(RuntimeMapBox(keys: elements, values: elements))
        defer {
            _ = runtimeReleaseObject(set)
            _ = runtimeReleaseObject(list)
            _ = runtimeReleaseObject(mutableList)
            _ = runtimeReleaseObject(map)
        }

        let setClass = __kk_any_javaClass(set)
        let listClass = __kk_any_javaClass(list)
        let mutableListClass = __kk_any_javaClass(mutableList)
        let mapClass = __kk_any_javaClass(map)
        defer {
            _ = runtimeReleaseObject(setClass)
            _ = runtimeReleaseObject(listClass)
            _ = runtimeReleaseObject(mutableListClass)
            _ = runtimeReleaseObject(mapClass)
        }

        #expect(runtimeJavaClassToStringText(setClass) == "class java.util.LinkedHashSet")
        #expect(runtimeJavaClassToStringText(listClass) == "class java.util.Arrays$ArrayList")
        #expect(runtimeJavaClassToStringText(mutableListClass) == "class java.util.ArrayList")
        #expect(runtimeJavaClassToStringText(mapClass) == "class java.util.LinkedHashMap")
    }

    @Test func primitiveJavaClassToStringUsesPrimitiveNames() {
        let cases: [(Int, String)] = [
            (Int(RuntimeTypeTokenEncoding.booleanBase), "boolean"),
            (Int(RuntimeTypeTokenEncoding.byteBase), "byte"),
            (Int(RuntimeTypeTokenEncoding.shortBase), "short"),
            (Int(RuntimeTypeTokenEncoding.intBase), "int"),
            (Int(RuntimeTypeTokenEncoding.longBase), "long"),
            (Int(RuntimeTypeTokenEncoding.charBase), "char"),
            (Int(RuntimeTypeTokenEncoding.floatBase), "float"),
            (Int(RuntimeTypeTokenEncoding.doubleBase), "double"),
            (Int(RuntimeTypeTokenEncoding.nullBase), "void"),
        ]
        for (token, expected) in cases {
            let javaClass = __kk_kclass_java_primitive_type(__kk_kclass_create(token, 0))
            #expect(runtimeJavaClassToStringText(javaClass) == expected)
            #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: __kk_class_toString(javaClass))) == expected)
        }
    }

    @Test func mandatoryClassAccessorsPreserveIdentityAndOptionalPredicatesRejectInvalidHandles() {
        let raw = __kk_kclass_java_primitive_type(__kk_kclass_create(
            Int(RuntimeTypeTokenEncoding.intBase), 0
        ))
        let token = __kk_java_class_identity_token(raw)
        #expect(token == Int(RuntimeTypeTokenEncoding.intBase))
        #expect(__kk_class_is_primitive(raw) == 1)
        #expect(__kk_class_is_array(raw) == 0)
        #expect(__kk_class_is_enum(raw) == 0)
        #expect(__kk_class_is_interface(raw) == 0)
        #expect(__kk_class_superclass(raw) == runtimeNullSentinelInt)
        #expect(__kk_class_component_type(raw) == runtimeNullSentinelInt)
        #expect(__kk_class_get_enclosing_class(raw) == runtimeNullSentinelInt)
        #expect(__kk_class_get_declaring_class(raw) == runtimeNullSentinelInt)
        #expect(runtimeTestStringValue(__kk_java_class_get_name(raw)) == "int")
        #expect(runtimeTestStringValue(__kk_class_simple_name(raw)) == "int")
        #expect(runtimeTestStringValue(__kk_class_canonical_name(raw)) == "int")
        #expect(runtimeTestStringValue(__kk_class_toString(raw)) == "int")
        #expect(__kk_class_kotlin(raw) == __kk_kclass_create(token, 0))
        let wrongKind = runtimeMakeStringRaw("not a Class")
        for invalid in [0, runtimeNullSentinelInt, wrongKind] {
            #expect(__kk_java_class_isInstance(invalid, 1) == 0)
            #expect(__kk_java_class_is_assignable_from(invalid, raw) == 0)
            #expect(__kk_java_class_is_assignable_from(raw, invalid) == 0)
        }
    }
}
