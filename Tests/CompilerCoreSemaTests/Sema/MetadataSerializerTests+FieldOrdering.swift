#if canImport(Testing)
@testable import CompilerCore
import Testing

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
