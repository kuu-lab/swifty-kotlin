@testable import CompilerCore
import CompilerJVMABI
@testable import CompilerTestSupport
import Testing

@Suite
struct JVMClassSignatureLeanTests {
    @Test
    func classfileSignaturePreservesParameterNamesErasureAndSupertypeKeys() throws {
        let parent = "Lfixture/親<Lfixture/箱<T𐐀;>;>.Nested<+[I-[[TT;*>;"
        let interface = "Lfixture/Face<TT;>;"
        let signature = "<𐐀:Ljava/lang/Object;:Ljava/lang/Runnable;:Ljava/io/Serializable;"
            + "T::Ljava/lang/Comparable<TT;>;>\(parent)\(interface)Lfixture/Raw;"
        var reader = JVMClassReader(bytes: try classFile(signature: signature))
        let info = try reader.read()

        #expect(info.genericSignature == signature)
        #expect(info.classTypeParameterNames == ["𐐀", "T"])
        #expect(info.javaClassTypeParameterBounds == [
            "𐐀": ["Ljava/lang/Object;", "Ljava/lang/Runnable;", "Ljava/io/Serializable;"],
            "T": ["Ljava/lang/Comparable<TT;>;"],
        ])
        #expect(info.genericSupertypeSignatures == ["fixture/親": parent, "fixture/Face": interface])
    }

    @Test
    func preservesBoundAndSupertypeOrderSemantics() throws {
        let result = try LeanJVMRawClassfile.classSignature(
            "<A:Lpkg/Base;:Ljava/lang/Object;B:TC;>Lpkg/Super<TA;>;Lpkg/Outer.Inner<TB;>;Lpkg/Super<TB;>;"
        )
        #expect(result.parameters == ["A", "B"])
        #expect(result.bounds == ["A": ["Lpkg/Base;"], "B": ["TC;"]])
        #expect(result.supertypes == [
            "pkg/Outer.Inner": "Lpkg/Outer.Inner<TB;>;",
            "pkg/Super": "Lpkg/Super<TB;>;",
        ])
    }

    @Test
    func absentSignatureAndOmittedBounds() throws {
        let absent = try LeanJVMRawClassfile.classSignature(nil)
        #expect(absent.parameters.isEmpty && absent.bounds.isEmpty && absent.supertypes.isEmpty)
        let unbounded = try LeanJVMRawClassfile.classSignature("<A:T:Long:>Ljava/lang/Object;")
        #expect(unbounded.parameters == ["A", "T", "Long"])
        #expect(unbounded.bounds.isEmpty && unbounded.supertypes.isEmpty)
    }

    @Test(arguments: [
        "", "<T:Ljava/lang/Object;>", "<T:", "<:LA;>LB;", "<>LA;", "<T::>LA;",
        "<T:TU>LA;", "<T:LA<>;>LB;", "Lpkg/Super", "Lpkg/Super<TT;",
        "Lpkg/Super<TT;>", "Lpkg/Super<+I>;", "Lpkg/Super<-*>;",
        "Lpkg/Super<[V>;", "Lpkg/Super<T;>;", "Lpkg/Super<+[>;",
        "Lpkg/Super;TT;", "Lpkg/Super;Lpkg//Interface;", "Lpkg/Super;trailing",
    ])
    func rejectsMalformedClassfiles(signature: String) throws {
        var reader = JVMClassReader(bytes: try classFile(signature: signature))
        #expect(throws: JVMClassfileFormatError.self) { try reader.read() }
    }

    @Test
    func depthLimitAlsoAppliesToPrimitiveArrays() throws {
        func signature(_ dimensions: Int) -> String {
            "Lpkg/Super<+" + String(repeating: "[", count: dimensions) + "I>;"
        }
        #expect(try LeanJVMRawClassfile.classSignature(signature(62)).supertypes.count == 1)
        #expect(throws: JVMClassfileFormatError.self) {
            try LeanJVMRawClassfile.classSignature(signature(63))
        }
    }

    @Test
    func manyShortSupertypesFitTheGeneratedScanBuffer() throws {
        let generic = "Lpkg/Generic<*>;"
        let result = try LeanJVMRawClassfile.classSignature(String(repeating: "Lx;", count: 256) + generic)
        #expect(result.supertypes == ["pkg/Generic": generic])
    }

    private func classFile(signature: String) throws -> [UInt8] {
        func utf8(_ value: String) throws -> [UInt8] {
            let bytes = try JVMModifiedUTF8.encode(Array(value.utf16))
            return [1, UInt8(bytes.count >> 8), UInt8(truncatingIfNeeded: bytes.count)] + bytes
        }

        var bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52, 0, 7]
        bytes += try utf8("fixture/Provider")
        bytes += [7, 0, 1]
        bytes += try utf8("java/lang/Object")
        bytes += [7, 0, 3]
        bytes += try utf8("Signature")
        bytes += try utf8(signature)
        bytes += [0, 0x21, 0, 2, 0, 4, 0, 0, 0, 0, 0, 0, 0, 1]
        bytes += [0, 5, 0, 0, 0, 2, 0, 6]
        return bytes
    }
}

@Suite struct JVMValueGenericSignatureTests {
    @Test func sharedKotlinPropertyMetadataCarriersPreserveCoreIdentityAndFacts() {
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinClassProperty.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinClassProperty.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinFieldProperty.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinFieldProperty.self))
        let property: CompilerCore.JVMKotlinClassProperty = CompilerJVMABI.JVMKotlinClassProperty(
            name: "value", hasExtensionReceiver: true, getterName: "getValue", getterDescriptor: "()Ljava/lang/String;",
            hasGetterSignature: true, annotationsMethodName: "getValue$annotations", annotationsMethodDescriptor: "()V",
            fieldName: "value", fieldDescriptor: "Ljava/lang/String;", isNullable: true, isVar: true,
            setterName: "setValue", setterDescriptor: "(Ljava/lang/String;)V", isSourceVisible: false,
            isProtected: true, sourceType: "kotlin.String?", isMovedFromInterfaceCompanion: true)
        #expect(property.name == "value" && property.hasExtensionReceiver && property.hasGetterSignature)
        #expect(property.getterName == "getValue" && property.getterDescriptor == "()Ljava/lang/String;")
        #expect(property.annotationsMethodName == "getValue$annotations" && property.annotationsMethodDescriptor == "()V")
        #expect(property.fieldName == "value" && property.fieldDescriptor == "Ljava/lang/String;")
        #expect(property.isNullable && property.isVar && !property.isSourceVisible && property.isProtected)
        #expect(property.setterName == "setValue" && property.setterDescriptor == "(Ljava/lang/String;)V")
        #expect(property.sourceType == "kotlin.String?" && property.isMovedFromInterfaceCompanion)

        let field: CompilerCore.JVMKotlinFieldProperty = CompilerJVMABI.JVMKotlinFieldProperty(
            name: "raw", isVar: false, isSourceVisible: true, isProtected: false, sourceType: nil)
        #expect(field.name == "raw" && !field.isVar && field.isSourceVisible && !field.isProtected && field.sourceType == nil)
    }

    @Test func sharedScalarABIPreservesCoreTypeContracts() {
        let scalars: [(PrimitiveType, String, Int, JVMValueType, String)] = [
            (.boolean, "Z", 1, .boolean, "java/lang/Boolean"), (.char, "C", 1, .int, "java/lang/Character"),
            (.int, "I", 1, .int, "java/lang/Integer"), (.long, "J", 2, .long, "java/lang/Long"),
            (.float, "F", 1, .float, "java/lang/Float"), (.double, "D", 2, .double, "java/lang/Double"),
            (.uint, "I", 1, .int, "kotlin/UInt"), (.ulong, "J", 2, .long, "kotlin/ULong"),
            (.ubyte, "B", 1, .int, "kotlin/UByte"), (.ushort, "S", 1, .int, "kotlin/UShort"),
            (.byte, "B", 1, .int, "java/lang/Byte"), (.short, "S", 1, .int, "java/lang/Short"),
        ]
        for (primitive, descriptor, width, carrier, box) in scalars {
            let type = CompilerCore.JVMValueType.primitive(primitive)
            #expect(type.descriptor == descriptor)
            #expect(type.width == width)
            #expect(type.stackType == carrier)
            #expect(type.boxName == box)
            #expect(type.boxedCarrier == .reference(box, nullable: false))
            #expect(!type.isNullable)
            #expect(!type.isPlatform)
        }
        let array = CompilerCore.JVMValueType.unsignedArray(.uint, nullable: true)
        #expect(array.descriptor == "[I")
        #expect(array.referenceName == "[I")
        #expect(array.boxName == "kotlin/UIntArray")
        #expect(array.isNullable)
        for primitive: PrimitiveType in [.ubyte, .ushort, .uint, .ulong] {
            for nullable in [false, true] {
                let carrier = JVMValueType.unsignedArray(primitive, nullable: nullable)
                #expect(carrier.boxedCarrier == .reference("kotlin/" + primitive.kotlinName + "Array", nullable: nullable))
            }
        }
        let platform = CompilerCore.JVMValueType.reference("java/lang/Integer", nullable: true, platform: true)
        #expect(platform.descriptor == "Ljava/lang/Integer;")
        #expect(platform.numericCarrier == .int)
        #expect(platform.isPlatform)
        #expect(platform.isNullable)
        #expect(platform.boxedCarrier == platform)
        #expect(CompilerCore.JVMValueType.reference("java/lang/Object", nullable: false).boxedCarrier
                == .reference("java/lang/Object", nullable: false))
        #expect(CompilerCore.JVMValueType.string.boxedCarrier == .string)
        #expect(CompilerCore.JVMValueType.unit.boxedCarrier == .unit)
        #expect(CompilerCore.JVMValueType.unit.width == 0)
        #expect(CompilerCore.JVMValueType.unit.withBoxedUnit == .reference("kotlin/Unit", nullable: false))
    }

    @Test func sharedSuspendAndTopLevelPropertyCarriersPreserveCoreTypeIdentity() {
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinFunction.TypeParameter.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinCallableTypeParameter.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinSuspendFunction.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinSuspendFunction.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinTopLevelProperty.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinTopLevelProperty.self))
        let generic: CompilerCore.JVMKotlinFunction.TypeParameter = CompilerJVMABI.JVMKotlinCallableTypeParameter(
            name: "T", bounds: ["kotlin.Any", "fixture.Marker"])
        let suspend: CompilerCore.JVMKotlinSuspendFunction = CompilerJVMABI.JVMKotlinSuspendFunction(
            name: "probe", result: .reference("java/lang/Object", nullable: true), sourceResult: "T?",
            parameters: [.init(name: "value", isNullable: true, sourceType: "T?"),
                         .init(name: nil, isNullable: false, sourceType: nil)],
            receiverIsNullable: true, typeParameters: [generic])
        #expect(suspend.name == "probe" && suspend.result.descriptor == "Ljava/lang/Object;" && suspend.result.isNullable)
        #expect(suspend.sourceResult == "T?" && suspend.receiverIsNullable == true)
        #expect(suspend.parameters[0].name == "value" && suspend.parameters[0].isNullable && suspend.parameters[0].sourceType == "T?")
        #expect(suspend.parameters[1].name == nil && !suspend.parameters[1].isNullable && suspend.parameters[1].sourceType == nil)
        #expect(suspend.typeParameters[0].name == "T" && suspend.typeParameters[0].bounds == ["kotlin.Any", "fixture.Marker"])
        var property: CompilerCore.JVMKotlinTopLevelProperty = CompilerJVMABI.JVMKotlinTopLevelProperty(
            name: "first", receiver: "fixture.Box<T>", result: "T?",
            getterName: "readFirst", getterDescriptor: "(Lfixture/Box;)Ljava/lang/Object;")
        #expect(property.typeParameters.isEmpty)
        property.typeParameters = [generic]
        #expect(property.typeParameters[0].name == "T" && property.name == "first")
        #expect(property.receiver == "fixture.Box<T>" && property.result == "T?")
        #expect(property.getterName == "readFirst" && property.getterDescriptor == "(Lfixture/Box;)Ljava/lang/Object;")
    }

    private let wrapper = JVMValueType.reference("Box", nullable: false)
    private let list = JVMValueType.reference("java/util/List", nullable: false)
    private let object = JVMValueType.reference("java/lang/Object", nullable: false)

    @Test func reconstructsFormalsReceiverInputAndOutput() throws {
        let source = method(
            "<A:Ljava/lang/Object;>(LBox<+Ljava/lang/String;>;LBox<-[TA;>;TA;)LBox<*>;",
            parameters: [wrapper, wrapper, object],
            result: wrapper
        )
        let physical = JVMFunctionReference(name: "test", parameters: [list, list, list, object], result: list, owner: "Box")
        let values = ["Box": ("Ljava/util/List<TT;>;", "Ljava/util/List<+TT;>;", ["T"])]
        #expect(try adaptedValueSignature(
            signature: source.genericSignature, logicalParameters: source.reference.parameters, logicalResult: source.reference.result,
            physicalParameters: physical.parameters, physicalResult: physical.result, physicalOwner: physical.owner,
            receiverOffset: 1, values: values
        ) ==
            "<A:Ljava/lang/Object;>(Ljava/util/List<+TT;>;Ljava/util/List<Ljava/lang/String;>;Ljava/util/List<+[TA;>;TA;)Ljava/util/List<Ljava/lang/Object;>;")
    }

    @Test func substitutesNestedOwnerArgumentsAndRetriesExpandedOutput() throws {
        let nested = "L例/外<Ljava/lang/String;>.内<Ljava/util/List<T型;>;>;"
        let template = String(repeating: "TT;", count: 12)
        let source = method("(LBox<\(nested)>;)V", parameters: [wrapper])
        let physical = JVMFunctionReference(name: "test", parameters: [list], result: .unit)
        let values = ["Box": ("Ljava/util/List<TT;>;", "L例/外<\(template)>.内<TT;>;", ["T"])]
        #expect(try adaptedValueSignature(
            signature: source.genericSignature, logicalParameters: source.reference.parameters, logicalResult: source.reference.result,
            physicalParameters: physical.parameters, physicalResult: physical.result, physicalOwner: physical.owner,
            receiverOffset: 0, values: values
        ) ==
            "(L例/外<\(String(repeating: nested, count: 12))>.内<\(nested)>;)V")
    }

    @Test func retainsUnchangedTypesAndUsesErasedDescriptorsForArrayAndVariableCarriers() throws {
        let other = JVMValueType.reference("Other", nullable: false)
        let source = method("(LBox<*>;LOther<TT;>;LBox<*>;)LOther<TT;>;", parameters: [wrapper, other, wrapper], result: other)
        let array = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
        let physical = JVMFunctionReference(name: "test", parameters: [.int, .long, array, object, wrapper], result: object)
        let values = ["Box": ("[TT;", "[TT;", ["T"]), "Other": ("TT;", "TT;", ["T"])]
        #expect(try adaptedValueSignature(
            signature: source.genericSignature, logicalParameters: source.reference.parameters, logicalResult: source.reference.result,
            physicalParameters: physical.parameters, physicalResult: physical.result, physicalOwner: physical.owner,
            receiverOffset: 2, values: values
        ) ==
            "(IJ[Ljava/lang/Object;Ljava/lang/Object;LBox<*>;)Ljava/lang/Object;")
        #expect(try adaptedValueSignature(
            signature: source.genericSignature, logicalParameters: source.reference.parameters, logicalResult: source.reference.result,
            physicalParameters: physical.parameters, physicalResult: physical.result, physicalOwner: physical.owner,
            receiverOffset: 1, values: values
        ) == nil)
    }

    private func method(_ signature: String, parameters: [JVMValueType], result: JVMValueType = .unit) -> JVMFunction {
        JVMFunction(
            reference: JVMFunctionReference(name: "test", parameters: parameters, result: result),
            isPrivate: false,
            locals: [],
            parameterCount: parameters.count,
            instructions: [],
            parameterNames: [],
            isInternal: false,
            genericSignature: signature
        )
    }
}

@Suite struct JVMAnnotationPrimitiveTests {
    @Test func narrowsIntOnlyWithinInclusiveBounds() throws {
        let builder = try JVMProgramBuilder(context: semaContext(from: "", includeStdlib: false))
        let ranges: [(type: JVMValueType, tag: UInt8, lower: Int32, upper: Int32)] = [
            (.byte, UInt8(ascii: "B"), -128, 127),
            (.short, UInt8(ascii: "S"), -32_768, 32_767),
            (.char, UInt8(ascii: "C"), 0, 65_535),
        ]
        for (type, tag, lower, upper) in ranges {
            for number in [lower, upper] {
                let result = try builder.checkedAnnotationValue(.constant(.int(number)), type: type)
                guard case let .integral(actual, actualTag) = result else {
                    Issue.record("Expected a tagged integral value for \(type).")
                    continue
                }
                #expect(actual == number)
                #expect(actualTag == tag)
            }
            for number in [lower - 1, upper + 1, Int32.min, Int32.max] {
                try expectMismatch(.constant(.int(number)), type: type, builder: builder)
            }
        }
    }

    @Test func widensBothIntExtremesAndChecksPrimitiveKinds() throws {
        let builder = try JVMProgramBuilder(context: semaContext(from: "", includeStdlib: false))
        for number in [Int32.min, Int32.max] {
            let result = try builder.checkedAnnotationValue(.constant(.int(number)), type: .long)
            guard case let .constant(.long(actual)) = result else {
                Issue.record("Expected a Long annotation value.")
                continue
            }
            #expect(actual == Int64(number))
        }

        let stringType = JVMValueType.reference("java/lang/String", nullable: true, platform: true)
        let stringValue = try builder.checkedAnnotationValue(.constant(.string("text")), type: stringType)
        guard case let .constant(.string(text)) = stringValue else {
            Issue.record("Expected a String annotation value.")
            return
        }
        #expect(text == "text")
        let rejected: [(JVMAnnotationValue, JVMValueType)] = [
            (.constant(.long(1)), .int),
            (.constant(.int(1)), .uint),
            (.constant(.float(1)), .double),
            (.constant(.double(1)), .float),
            (.constant(.boolean(true)), .int),
            (.constant(.null), stringType),
            (.constant(.string("text")), .reference("java/lang/Object", nullable: true)),
            (.integral(0, UInt8(ascii: "I")), .int),
        ]
        for (value, type) in rejected {
            try expectMismatch(value, type: type, builder: builder)
        }
    }

    @Test func preservesMatchingTagsAndChecksArrayElements() throws {
        let builder = try JVMProgramBuilder(context: semaContext(from: "", includeStdlib: false))
        let byte = UInt8(ascii: "B")
        let array = JVMValueType.reference("[B", nullable: false)
        let result = try builder.checkedAnnotationValue(
            .array([.integral(-128, byte), .constant(.int(127))]), type: array
        )
        guard case let .array(elements) = result, elements.count == 2,
              case let .integral(lower, lowerTag) = elements[0],
              case let .integral(upper, upperTag) = elements[1]
        else {
            Issue.record("Expected two tagged integral array elements.")
            return
        }
        #expect(lower == -128 && lowerTag == byte)
        #expect(upper == 127 && upperTag == byte)

        try expectMismatch(.array([.constant(.int(128))]), type: array, builder: builder, element: .byte)
        try expectMismatch(.integral(-128, byte), type: .short, builder: builder)
        try expectMismatch(.integral(-128, byte), type: .ubyte, builder: builder)
    }

    private func expectMismatch(
        _ value: JVMAnnotationValue, type: JVMValueType, builder: JVMProgramBuilder,
        element: JVMValueType? = nil
    ) throws {
        do {
            _ = try builder.checkedAnnotationValue(value, type: type)
            Issue.record("Expected an annotation argument mismatch for \(type).")
        } catch let error as JVMFrontendError {
            #expect(error.message == "JVM annotation argument does not match element type \((element ?? type).descriptor).")
        }
    }
}

@Suite
struct JVMAnnotationValueParityTests {
    @Test
    func importsAnnotationDefaultsFromClassfile() throws {
        var fixture = Fixture()
        for _ in 0..<256 {
            _ = fixture.utf8("unused")
        }
        let negativeInt = fixture.constant(3, [0xFE, 0xDC, 0xBA, 0x98])
        let negativeLong = fixture.constant(5, [0xFE, 0xDC, 0xBA, 0x98, 0x76, 0x54, 0x32, 0x10])
        let float = fixture.constant(4, [0x80, 0, 0, 0])
        let double = fixture.constant(6, [0xC0, 0x12, 0, 0, 0, 0, 0, 0])
        let byte = fixture.constant(3, [0xFF, 0xFF, 0xFF, 0x81])
        let char = fixture.constant(3, [0, 0, 0xAB, 0xCD])
        let short = fixture.constant(3, [0xFF, 0xFF, 0x80, 1])
        let one = fixture.constant(3, [0, 0, 0, 1])
        let string = fixture.utf8("text")
        let stringConstant = fixture.constant(8, u2(string))
        let enumType = fixture.utf8("Lexample/Choice;")
        let enumName = fixture.utf8("SELECTED")
        let classType = fixture.utf8("Ljava/lang/String;")
        let nestedType = fixture.utf8("Lexample/Nested;")
        let nestedPair = fixture.utf8("value")

        let stringArray = array([ref(115, string), ref(115, stringConstant)])
        let nested = [UInt8(64)] + u2(nestedType) + u2(1) + u2(nestedPair) + stringArray
        let cases: [(String, [UInt8], Value)] = [
            ("()B", ref(66, byte), .integral(-127, 66)),
            ("()C", ref(67, char), .integral(0xABCD, 67)),
            ("()S", ref(83, short), .integral(-32767, 83)),
            ("()I", ref(73, negativeInt), .int(-19_088_744)),
            ("()J", ref(74, negativeLong), .long(-81_985_529_216_486_896)),
            ("()F", ref(70, float), .floatBits(0x8000_0000)),
            ("()D", ref(68, double), .doubleBits(0xC012_0000_0000_0000)),
            ("()Z", ref(90, one), .boolean(true)),
            ("()Ljava/lang/String;", ref(115, string), .string("text")),
            ("()Lexample/Choice;", ref(101, enumType) + u2(enumName), .enumEntry("Lexample/Choice;", "SELECTED")),
            ("()Ljava/lang/Class;", ref(99, classType), .classType("Ljava/lang/String;")),
            ("()[Ljava/lang/String;", stringArray, .array([.string("text"), .string("text")])),
            ("()Lexample/Nested;", nested, .annotation("Lexample/Nested;", ["value"], [.array([.string("text"), .string("text")])])),
        ]
        for (index, item) in cases.enumerated() {
            fixture.addDefault(name: "element\(index)", descriptor: item.0, value: item.1)
        }

        let info = try fixture.read()
        #expect(info.methods.compactMap { $0.annotationDefault.map(Value.init) } == cases.map { $0.2 })
    }

    @Test
    func preservesConstantPoolLookupRules() throws {
        var fixture = Fixture()
        let text = fixture.utf8("fallback")
        let constant = fixture.constant(8, u2(text))
        fixture.addDefault(value: ref(73, constant))
        #expect(try fixture.read().methods.first?.annotationDefault.map(Value.init) == .string("fallback"))

        for value in [ref(66, constant), ref(90, constant), ref(115, 0), ref(99, constant)] {
            var invalid = fixture
            invalid.addDefault(name: "invalid", value: value)
            #expect(throws: JVMClassfileFormatError.self) { try invalid.read() }
        }
    }

    @Test
    func preservesDecodeAndMetadataSkipDepthBoundaries() throws {
        let arrayHeader: [UInt8] = [91, 0, 1]
        let emptyArray = array([])
        var fixture = Fixture()
        let nestedType = fixture.utf8("Lexample/Nested;")
        let name = fixture.utf8("value")
        let annotationHeader = [UInt8(64)] + u2(nestedType) + u2(1) + u2(name)
        let emptyAnnotation = [UInt8(64)] + u2(nestedType) + u2(0)

        for (header, leaf, maxDepth) in [
            (arrayHeader, emptyArray, 63),
            (arrayHeader, emptyAnnotation, 62),
            (annotationHeader, emptyArray, 63),
            (annotationHeader, emptyAnnotation, 62),
        ] {
            for depth in maxDepth...(maxDepth + 1) {
                var copy = fixture
                copy.addDefault(value: Array(repeating: header, count: depth).flatMap { $0 } + leaf)
                if depth == maxDepth {
                    #expect(try copy.read().methods.first?.annotationDefault != nil)
                } else {
                    #expect(throws: JVMClassfileFormatError.self) { try copy.read() }
                }
            }
        }

        for depth in [63, 64] {
            var copy = fixture
            let skipped = Array(repeating: arrayHeader, count: depth).flatMap { $0 } + emptyAnnotation
            copy.addMetadataAfter(skipping: skipped)
            #expect(try copy.read().hasKotlinMetadata == (depth == 63))
        }
    }

    @Test
    func rejectsEveryTruncatedPrefixAndUnknownTags() throws {
        var fixture = Fixture()
        let descriptor = fixture.utf8("Lexample/Nested;")
        let name = fixture.utf8("value")
        let constant = fixture.constant(3, [0, 0, 0, 1])
        let nested = [UInt8(64)] + u2(descriptor) + u2(1) + u2(name) + array([ref(73, constant)])
        for length in nested.indices {
            var copy = fixture
            copy.addDefault(value: Array(nested.prefix(length)))
            #expect(throws: JVMClassfileFormatError.self) { try copy.read() }
        }
        for value in [[UInt8(255)], array([[255]]), nested + [0]] {
            var copy = fixture
            copy.addDefault(value: value)
            #expect(throws: JVMClassfileFormatError.self) { try copy.read() }
        }
        for value in [nested, Array(nested.dropLast()), array([[255]]), ref(115, 0)] {
            var copy = fixture
            copy.addMetadataAfter(skipping: value)
            #expect(try copy.read().hasKotlinMetadata == (value == nested || value == ref(115, 0)))
        }
    }

    private indirect enum Value: Equatable {
        case int(Int32), long(Int64), floatBits(UInt32), doubleBits(UInt64), boolean(Bool), string(String), null
        case integral(Int32, UInt8), enumEntry(String, String), classType(String)
        case array([Value]), annotation(String, [String], [Value])

        init(_ value: JVMAnnotationValue) {
            switch value {
            case let .constant(constant):
                switch constant {
                case let .int(value): self = .int(value)
                case let .long(value): self = .long(value)
                case let .float(value): self = .floatBits(value.bitPattern)
                case let .double(value): self = .doubleBits(value.bitPattern)
                case let .boolean(value): self = .boolean(value)
                case let .string(value): self = .string(value)
                case .null: self = .null
                }
            case let .integral(value, tag): self = .integral(value, tag)
            case let .classType(descriptor): self = .classType(descriptor)
            case let .enumEntry(descriptor, name): self = .enumEntry(descriptor, name)
            case let .array(values): self = .array(values.map(Value.init))
            case let .annotation(annotation):
                self = .annotation(annotation.descriptor, annotation.values.map { $0.0 }, annotation.values.map { Value($0.1) })
            }
        }
    }

    private static func u2(_ value: UInt16) -> [UInt8] {
        [UInt8(value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    private func u2(_ value: UInt16) -> [UInt8] { Self.u2(value) }

    private func ref(_ tag: UInt8, _ index: UInt16) -> [UInt8] {
        [tag] + u2(index)
    }

    private func array(_ values: [[UInt8]]) -> [UInt8] {
        [91] + u2(UInt16(values.count)) + values.flatMap { $0 }
    }

    private struct Fixture {
        private var pool: [UInt8] = []
        private var nextIndex: UInt16 = 1
        private var defaults: [[UInt8]] = []
        private var classAttributes: [[UInt8]] = []

        mutating func constant(_ tag: UInt8, _ payload: [UInt8]) -> UInt16 {
            let index = nextIndex
            nextIndex += tag == 5 || tag == 6 ? 2 : 1
            pool.append(tag)
            pool.append(contentsOf: payload)
            return index
        }

        mutating func utf8(_ value: String) -> UInt16 {
            constant(1, u2(UInt16(value.utf8.count)) + Array(value.utf8))
        }

        private mutating func attribute(_ name: String, _ payload: [UInt8]) -> [UInt8] {
            let nameIndex = utf8(name)
            let length = UInt32(payload.count)
            return u2(nameIndex) + u2(UInt16(length >> 16)) + u2(UInt16(truncatingIfNeeded: length)) + payload
        }

        mutating func addDefault(name: String = "element", descriptor: String = "()I", value: [UInt8]) {
            let nameIndex = utf8(name)
            let descriptorIndex = utf8(descriptor)
            let defaultAttribute = attribute("AnnotationDefault", value)
            let header = u2(0x0401) + u2(nameIndex) + u2(descriptorIndex) + u2(1)
            defaults.append(header + defaultAttribute)
        }

        mutating func addMetadataAfter(skipping value: [UInt8]) {
            let unknown = utf8("Lexample/Other;")
            let member = utf8("member")
            let metadata = utf8("Lkotlin/Metadata;")
            let kind = utf8("k")
            let fileFacade = constant(3, [0, 0, 0, 2])
            let first = u2(unknown) + u2(1) + u2(member) + value
            let second = u2(metadata) + u2(1) + u2(kind) + [73] + u2(fileFacade)
            let annotations = attribute("RuntimeInvisibleAnnotations", u2(2) + first + second)
            classAttributes.append(annotations)
        }

        func read() throws -> JVMClassInfo {
            var fixture = self
            let name = fixture.utf8("example/Annotation")
            let superclass = fixture.utf8("java/lang/Object")
            let annotationInterface = fixture.utf8("java/lang/annotation/Annotation")
            let this = fixture.constant(7, u2(name))
            let base = fixture.constant(7, u2(superclass))
            let interface = fixture.constant(7, u2(annotationInterface))
            var bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52]
            bytes += u2(fixture.nextIndex)
            bytes += fixture.pool
            bytes += u2(0x2601) + u2(this) + u2(base) + u2(1) + u2(interface) + u2(0)
            bytes += u2(UInt16(defaults.count)) + defaults.flatMap { $0 }
            bytes += u2(UInt16(classAttributes.count)) + classAttributes.flatMap { $0 }
            var reader = JVMClassReader(bytes: bytes)
            return try reader.read()
        }
    }
}
