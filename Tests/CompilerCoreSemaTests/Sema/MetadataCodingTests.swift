@testable import CompilerCore
import Foundation
import Testing

extension MetadataSerializerTests {
    @Test func testInfixModifierRoundTrip() throws {
        let record = MetadataRecord(kind: .function, fqName: "test.combine", isInfix: true)
        let decoded = try #require(MetadataDecoder().decode(MetadataEncoder().serialize([record])).first)
        #expect(decoded.isInfix)
        let legacy = try #require(MetadataDecoder().decode("symbols=1\nfunction _KK fq=test.legacy schema=v1\n").first)
        #expect(!legacy.isInfix)
    }

    @Test func testContractImplicationsRoundTrip() throws {
        let effects = [
            ContractImplicationEffect(parameterIndex: 2, returnCondition: .returnsFalse, argumentCondition: .isType,
                                      targetTypeSignature: "Ltest_Pair<+Lkotlin_String;,-Lkotlin_String;>;"),
            ContractImplicationEffect(parameterIndex: 0, returnCondition: .returnsTrue, argumentCondition: .nonNull),
            ContractImplicationEffect(parameterIndex: 1, returnCondition: .returnsNotNull, argumentCondition: .booleanTrue),
            ContractImplicationEffect(parameterIndex: 0, returnCondition: .normally, argumentCondition: .booleanFalse),
            ContractImplicationEffect(target: .extensionReceiver, returnCondition: .returnsTrue,
                argumentCondition: .isType, targetTypeSignature: "Ltest_Error;"),
        ]
        let record = MetadataRecord(kind: .function, fqName: "test.present", contractImplicationEffects: effects)
        let decoded = try #require(MetadataDecoder().decode(MetadataEncoder().serialize([record])).first)
        #expect(decoded.contractImplicationEffects == effects)
        let legacy = try #require(MetadataDecoder().decode("symbols=1\nfunction _KK fq=test.legacy schema=v1\n").first)
        #expect(legacy.contractImplicationEffects.isEmpty)
    }

    @Test func testInputOnlyTypeParametersRoundTrip() throws {
        let record = MetadataRecord(
            kind: .function, mangledName: "_KK_contains", fqName: "test.contains",
            callableTypeParameterSignatures: ["T0", "T1"], inputOnlyTypeParameterIndices: [1]
        )
        let decoded = try #require(MetadataDecoder().decode(MetadataEncoder().serialize([record])).first)
        #expect(decoded.inputOnlyTypeParameterIndices == [1])
        #expect(decoded.callableTypeParameterSignatures == ["T0", "T1"])
        let legacy = try #require(MetadataDecoder().decode("symbols=1\nfunction _KK fq=test.legacy schema=v1\n").first)
        #expect(legacy.inputOnlyTypeParameterIndices.isEmpty)
    }

    @Test func testDecodeDataClassFlag() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nclass _KK fq=test.Data schema=v1 dataClass=1\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].isDataClass)
    }

    @Test func testDecodeSealedClassWithSubs() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nclass _KK fq=test.Sealed schema=v1 sealedClass=1 sealedSubs=test.SubA,test.SubB\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].isSealedClass)
        #expect(records[0].sealedSubclassFQNames == ["test.SubA", "test.SubB"])
    }

    @Test func testDecodeValueClass() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nclass _KK fq=test.Wrapper schema=v1 valueClass=1 valueUnderlying=I\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].isValueClass)
        #expect(records[0].valueClassUnderlyingTypeSig == "I")
    }

    @Test func testDecodeConstructorWithLink() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nconstructor _KK fq=test.Foo.init schema=v1 arity=1 suspend=0 inline=0 sig=F1<I,U> link=Foo_init\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].kind == .constructor)
        #expect(records[0].externalLinkName == "Foo_init")
    }

    @Test func testDecodePropertyWithSig() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nproperty _KK fq=test.x schema=v1 sig=I\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].kind == .property)
        #expect(records[0].typeSignature == "I")
    }

    @Test func testDecodeEmptyContent() {
        let decoder = MetadataDecoder()
        let records = decoder.decode("")
        #expect(records.isEmpty)
    }

    @Test func testDecodeOnlySymbolsHeader() {
        let decoder = MetadataDecoder()
        let records = decoder.decode("symbols=0\n")
        #expect(records.isEmpty)
    }

    @Test func testDecodeSkipsLinesWithoutFQ() {
        let decoder = MetadataDecoder()
        // A line without fq= should be skipped
        let content = "symbols=1\nfunction _KK arity=2\n"
        let records = decoder.decode(content)
        #expect(records.isEmpty)
    }

    @Test func testDecodeSkipsUnknownKind() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nunknownKind _KK fq=test.fn schema=v1\n"
        let records = decoder.decode(content)
        #expect(records.isEmpty)
    }

    @Test func testDecodeMultipleRecords() {
        let decoder = MetadataDecoder()
        let content = """
        symbols=2
        function _KK1 fq=test.fn1 schema=v1 arity=0 suspend=0 inline=0
        class _KK2 fq=test.Cls schema=v1
        """
        let records = decoder.decode(content)
        #expect(records.count == 2)
        #expect(records[0].kind == .function)
        #expect(records[1].kind == .class)
    }

    // MARK: - Encode/Decode round-trip

    @Test func testSerializeDeserializeRoundTripFunction() {
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let original = MetadataRecord(
            kind: .function,
            mangledName: "_KK_test__add__F__sig",
            fqName: "test.add",
            arity: 2,
            isSuspend: true,
            isInline: true,
            typeSignature: "F2<I,I,I>"
        )
        let serialized = encoder.serialize([original])
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == original.kind)
        #expect(decoded[0].fqName == original.fqName)
        #expect(decoded[0].arity == original.arity)
        #expect(decoded[0].isSuspend == original.isSuspend)
        #expect(decoded[0].isInline == original.isInline)
        #expect(decoded[0].typeSignature == original.typeSignature)
    }

    @Test func testSerializeDeserializeRoundTripClassWithLayout() {
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let original = MetadataRecord(
            kind: .class,
            mangledName: "_KK_test__Foo__C__",
            fqName: "test.Foo",
            declaredFieldCount: 2,
            declaredInstanceSizeWords: 4,
            declaredVtableSize: 3,
            declaredItableSize: 1,
            superFQName: "test.Base",
            isDataClass: true,
            isSealedClass: true,
            sealedSubclassFQNames: ["test.SubA"]
        )
        let serialized = encoder.serialize([original])
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == .class)
        #expect(decoded[0].fqName == "test.Foo")
        #expect(decoded[0].declaredFieldCount == 2)
        #expect(decoded[0].declaredInstanceSizeWords == 4)
        #expect(decoded[0].declaredVtableSize == 3)
        #expect(decoded[0].declaredItableSize == 1)
        #expect(decoded[0].superFQName == "test.Base")
        #expect(decoded[0].isDataClass)
        #expect(decoded[0].isSealedClass)
        #expect(decoded[0].sealedSubclassFQNames == ["test.SubA"])
    }

    @Test func testSerializeDeserializeRoundTripValueClass() {
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let original = MetadataRecord(
            kind: .class,
            mangledName: "_KK_test__W__C__",
            fqName: "test.W",
            isValueClass: true,
            valueClassUnderlyingTypeSig: "I"
        )
        let serialized = encoder.serialize([original])
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].isValueClass)
        #expect(decoded[0].valueClassUnderlyingTypeSig == "I")
    }

    @Test func testSerializeDeserializeRoundTripAnnotations() {
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let original = MetadataRecord(
            kind: .function,
            mangledName: "_KK_test__fn__F__",
            fqName: "test.fn",
            annotations: [
                MetadataAnnotationRecord(
                    annotationFQName: "kotlin.Deprecated",
                    arguments: ["Use newFn"],
                    useSiteTarget: "get"
                ),
                MetadataAnnotationRecord(
                    annotationFQName: "kotlin.JvmStatic"
                ),
            ]
        )
        let serialized = encoder.serialize([original])
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].annotations.count == 2)
        #expect(decoded[0].annotations[0].annotationFQName == "kotlin.Deprecated")
        #expect(decoded[0].annotations[0].arguments == ["Use newFn"])
        #expect(decoded[0].annotations[0].useSiteTarget == "get")
        #expect(decoded[0].annotations[1].annotationFQName == "kotlin.JvmStatic")
    }

    @Test func testSerializeDeserializeRoundTripMultipleRecords() {
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let records = [
            MetadataRecord(kind: .function, mangledName: "m1", fqName: "test.fn1", arity: 0),
            MetadataRecord(kind: .class, mangledName: "m2", fqName: "test.Cls"),
            MetadataRecord(kind: .interface, mangledName: "m3", fqName: "test.IFace"),
            MetadataRecord(kind: .property, mangledName: "m4", fqName: "test.prop", typeSignature: "I"),
            MetadataRecord(kind: .object, mangledName: "m5", fqName: "test.Obj"),
        ]
        let serialized = encoder.serialize(records)
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 5)
        #expect(decoded[0].kind == .function)
        #expect(decoded[1].kind == .class)
        #expect(decoded[2].kind == .interface)
        #expect(decoded[3].kind == .property)
        #expect(decoded[4].kind == .object)
    }

    // MARK: - symbolKindFromMetadata

    @Test func testSymbolKindFromMetadataAllKinds() {
        let decoder = MetadataDecoder()
        let mapping: [(String, SymbolKind)] = [
            ("package", .package),
            ("class", .class),
            ("interface", .interface),
            ("object", .object),
            ("enumClass", .enumClass),
            ("annotationClass", .annotationClass),
            ("typeAlias", .typeAlias),
            ("function", .function),
            ("constructor", .constructor),
            ("property", .property),
            ("field", .field),
            ("typeParameter", .typeParameter),
            ("valueParameter", .valueParameter),
            ("local", .local),
            ("label", .label),
        ]
        for (token, expectedKind) in mapping {
            let result = decoder.symbolKindFromMetadata(token)
            #expect(result == expectedKind, "Expected \(expectedKind) for token '\(token)'")
        }
    }

    @Test func testSymbolKindFromMetadataReturnsNilForUnknown() {
        let decoder = MetadataDecoder()
        #expect(decoder.symbolKindFromMetadata("unknownType") == nil)
        #expect(decoder.symbolKindFromMetadata("") == nil)
        #expect(decoder.symbolKindFromMetadata("CLASS") == nil)
    }

    // MARK: - MetadataEncoder annotation encoding edge cases

    @Test func testSerializeAnnotationWithEmptyArguments() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_KK",
            fqName: "test.fn",
            annotations: [
                MetadataAnnotationRecord(annotationFQName: "kotlin.JvmStatic"),
            ]
        )
        let output = encoder.serialize([record])
        #expect(output.contains("annotations=kotlin.JvmStatic"))
    }

    @Test func testSerializeAnnotationWithUseSiteTargetAndArgs() {
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_KK",
            fqName: "test.fn",
            annotations: [
                MetadataAnnotationRecord(
                    annotationFQName: "kotlin.Deprecated",
                    arguments: ["msg1", "msg2"],
                    useSiteTarget: "set"
                ),
            ]
        )
        let serialized = encoder.serialize([record])
        let decoded = decoder.decode(serialized)
        #expect(decoded[0].annotations.count == 1)
        #expect(decoded[0].annotations[0].annotationFQName == "kotlin.Deprecated")
        #expect(decoded[0].annotations[0].arguments == ["msg1", "msg2"])
        #expect(decoded[0].annotations[0].useSiteTarget == "set")
    }

    // MARK: - Nominal kinds coverage

    @Test func testSerializeInterfaceRecord() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .interface,
            mangledName: "_KK_test__IFoo__I__",
            fqName: "test.IFoo",
            declaredVtableSize: 1
        )
        let output = encoder.serialize([record])
        #expect(output.contains("interface"))
        #expect(output.contains("vtable=1"))
    }

    @Test func testSerializeObjectRecord() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .object,
            mangledName: "_KK_test__Companion__O__",
            fqName: "test.Companion",
            declaredInstanceSizeWords: 1
        )
        let output = encoder.serialize([record])
        #expect(output.contains("object"))
        #expect(output.contains("layoutWords=1"))
    }

    @Test func testSerializeEnumClassRecord() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .enumClass,
            mangledName: "_KK_test__Color__E__",
            fqName: "test.Color",
            declaredFieldCount: 3
        )
        let output = encoder.serialize([record])
        #expect(output.contains("enumClass"))
        #expect(output.contains("fields=3"))
    }

    @Test func testSerializeAnnotationClassRecord() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .annotationClass,
            mangledName: "_KK_test__MyAnno__A__",
            fqName: "test.MyAnno"
        )
        let output = encoder.serialize([record])
        #expect(output.contains("annotationClass"))
    }

    @Test func testDecodeFieldRecord() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nfield _KK fq=test.Foo.x schema=v1 sig=I\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].kind == .field)
    }

    @Test func testDecodeTypeAliasRecord() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\ntypeAlias _KK fq=test.MyInt schema=v1 sig=I\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].kind == .typeAlias)
        #expect(records[0].typeSignature == "I")
    }

    // MARK: - const val initializer values (KSP-635)

    @Test func testSerializeConstValueLiteral() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .property,
            mangledName: "_KK_test__PI__P__D",
            fqName: "test.PI",
            typeSignature: "D",
            constValueLiteral: "d:\(Double.pi.bitPattern)"
        )
        let output = encoder.serialize([record])
        #expect(output.contains("const=d:\(Double.pi.bitPattern)"))
    }

    @Test func testDecodePropertyWithConstValue() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nproperty _KK fq=test.PI schema=v1 sig=D const=d:\(Double.pi.bitPattern)\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].constValueLiteral == "d:\(Double.pi.bitPattern)")
    }

    @Test func testConstValueCoderRoundTripsLiteralKinds() {
        let interner = StringInterner()
        let kinds: [KIRExprKind] = [
            .intLiteral(-42),
            .longLiteral(Int64.min),
            .uintLiteral(UInt64(UInt32.max)),
            .ulongLiteral(UInt64.max),
            .floatLiteral(-1.5),
            .doubleLiteral(Double.pi),
            .charLiteral(0x1F600),
            .boolLiteral(true),
            .boolLiteral(false),
            .stringLiteral(interner.intern("hello world")),
        ]
        for kind in kinds {
            guard let encoded = MetadataConstValueCoder.encode(kind, resolver: { interner.resolve($0) }) else {
                Issue.record("failed to encode \(kind)")
                continue
            }
            #expect(!encoded.contains(" "))
            let decoded = MetadataConstValueCoder.decode(encoded, interner: { interner.intern($0) })
            #expect(decoded == kind)
        }
    }

    @Test func testConstValueCoderRejectsNonLiteralAndMalformedInput() {
        let interner = StringInterner()
        #expect(MetadataConstValueCoder.encode(.unit, resolver: { interner.resolve($0) }) == nil)
        #expect(MetadataConstValueCoder.decode("d", interner: { interner.intern($0) }) == nil)
        #expect(MetadataConstValueCoder.decode("z:1", interner: { interner.intern($0) }) == nil)
        #expect(MetadataConstValueCoder.decode("i:abc", interner: { interner.intern($0) }) == nil)
    }
}

@Suite
struct MetadataConstValueCoderTests {
    @Test
    func scalarBoundariesAndFloatBitsMatchLegacyEncoding() throws {
        let interner = StringInterner()
        let scalars: [KIRExprKind] = [
            .intLiteral(.min), .intLiteral(.max), .longLiteral(.min), .longLiteral(.max),
            .uintLiteral(.min), .uintLiteral(.max), .ulongLiteral(.min), .ulongLiteral(.max),
            .charLiteral(.min), .charLiteral(.max), .boolLiteral(false), .boolLiteral(true),
        ]
        let patterns: [UInt64] = [
            0, 0x8000_0000_0000_0000, 0x7FF8_0000_0000_0001, 0xFFF0_0000_0000_1234, .max,
        ]
        let floats = patterns.flatMap { bits -> [KIRExprKind] in
            [.floatLiteral(Double(bitPattern: bits)), .doubleLiteral(Double(bitPattern: bits))]
        }
        for literal in scalars + floats {
            let expected = try #require(legacyEncoding(literal, interner: interner))
            let encoded = try #require(MetadataConstValueCoder.encode(literal, resolver: interner.resolve))
            #expect(encoded == expected)
            let decoded = try #require(MetadataConstValueCoder.decode(encoded, interner: interner.intern))
            #expect(legacyEncoding(decoded, interner: interner) == expected)
        }
        #expect(MetadataConstValueCoder.encode(.unit, resolver: interner.resolve) == nil)
    }

    @Test
    func utf8ValuesRoundTripByteForByteBeforeInterning() throws {
        let texts = [
            "", "a", "ab", "abc", "abcd", "日本語 🐈", "e\u{301}", "x\0y", "end\u{FEFF}",
            String(repeating: "日本語\0x", count: 4096), "\u{FEFF}", "\u{FEFF}\u{FEFF}日本語",
        ]
        for text in texts {
            let interner = StringInterner()
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let encoded = try #require(MetadataConstValueCoder.encode(literal, resolver: interner.resolve))
            let legacyText = text.utf8.starts(with: [0xEF, 0xBB, 0xBF]) ? "\u{FEFF}" + text : text
            #expect(encoded == "s:" + Data(legacyText.utf8).base64EncodedString())
            var received: [UInt8]?
            let decoded = MetadataConstValueCoder.decode(encoded) { decodedText in
                received = Array(decodedText.utf8)
                return interner.intern(decodedText)
            }
            #expect(decoded == literal)
            #expect(received == Array(text.utf8))
        }
    }

    @Test
    func acceptedLegacyPayloadsAndFailuresMatch() {
        let interner = StringInterner()
        let samples = [
            "", "i", "z:1", "ulx:1", ":s", "b:0", "b:1", "b:", "b:2", "b:01", "b:+1", "b:false", "b:1\0",
            "s:", "s:====", "s:AAAA====", "s:AA=A", "s:AB==", "s:AAB=", "s:AA==AAAA", "s:AA=", "s:A===",
            "s:ABCD\n", "s:😀", "s:_w==", "s:/w==", "s:wIA=", "s:7aCA", "s:77u/", "s:77u/QQ==", "s:77u/77u/",
        ]
        let numbers = [
            "", "+", "-", "-0", "+0", "-000", "001", "+001", "-001", " 1", "1\n", "1:2", "1\0", "８",
            "9223372036854775807", "-9223372036854775808", "9223372036854775808", "-9223372036854775809",
            "18446744073709551615", "18446744073709551616", "4294967295", "4294967296",
            String(repeating: "0", count: 4096) + "1",
        ]
        let wireValues = samples + ["i", "l", "u", "ul", "c", "f", "d"].flatMap { tag in
            numbers.map { "\(tag):\($0)" }
        }
        for encoded in wireValues {
            let expected = legacyDecoding(encoded, interner: interner)
            let actual = MetadataConstValueCoder.decode(encoded, interner: interner.intern)
            #expect(
                actual.flatMap { legacyEncoding($0, interner: interner) } ==
                    expected.flatMap { legacyEncoding($0, interner: interner) },
                "\(encoded)"
            )
        }
    }

    private func legacyEncoding(_ kind: KIRExprKind, interner: StringInterner) -> String? {
        switch kind {
        case let .intLiteral(value): "i:\(value)"
        case let .longLiteral(value): "l:\(value)"
        case let .uintLiteral(value): "u:\(value)"
        case let .ulongLiteral(value): "ul:\(value)"
        case let .floatLiteral(value): "f:\(value.bitPattern)"
        case let .doubleLiteral(value): "d:\(value.bitPattern)"
        case let .charLiteral(value): "c:\(value)"
        case let .boolLiteral(value): "b:\(value ? 1 : 0)"
        case let .stringLiteral(value): "s:\(Data(interner.resolve(value).utf8).base64EncodedString())"
        default: nil
        }
    }

    private func legacyDecoding(_ encoded: String, interner: StringInterner) -> KIRExprKind? {
        guard let separator = encoded.firstIndex(of: ":") else { return nil }
        let tag = String(encoded[..<separator])
        let payload = String(encoded[encoded.index(after: separator)...])
        switch tag {
        case "i": return Int64(payload).map { .intLiteral($0) }
        case "l": return Int64(payload).map { .longLiteral($0) }
        case "u": return UInt64(payload).map { .uintLiteral($0) }
        case "ul": return UInt64(payload).map { .ulongLiteral($0) }
        case "f": return UInt64(payload).map { .floatLiteral(Double(bitPattern: $0)) }
        case "d": return UInt64(payload).map { .doubleLiteral(Double(bitPattern: $0)) }
        case "c": return UInt32(payload).map { .charLiteral($0) }
        case "b":
            guard payload == "0" || payload == "1" else { return nil }
            return .boolLiteral(payload == "1")
        case "s":
            guard let data = Data(base64Encoded: payload),
                  let text = String(data: data, encoding: .utf8)
            else { return nil }
            return .stringLiteral(interner.intern(text))
        default: return nil
        }
    }
}
