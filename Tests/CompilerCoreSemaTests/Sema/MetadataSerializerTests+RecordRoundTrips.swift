@testable import CompilerCore
import Testing

#if canImport(Testing)
extension MetadataSerializerTests {
    @Test
    func callableMetadataPreservesMaskOrderAndEmptySignature() {
        let record = MetadataRecord(
            kind: .function, mangledName: "_example", fqName: "sample.example", arity: 3,
            typeSignature: "", valueParameterIsVararg: [false, false, true],
            valueParameterAllowsNonLocalReturn: [true, false, false],
            valueParameterHasDefaultValues: [false, true, false],
            defaultStubExternalLinkName: "", externalLinkName: "example_impl"
        )
        let expected = "function _example fq=sample.example schema=v1 arity=3 suspend=0 inline=0 operator=0 infix=0"
            + " vararg=001 nonLocal=100 default=010 sig= link=example_impl"
        #expect(MetadataEncoder().serializedMetadataLine(record) == expected)
    }
}
#endif

extension MetadataSerializerTests {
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

}
