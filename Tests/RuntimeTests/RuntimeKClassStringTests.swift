@testable import Runtime
import Testing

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

    @Test func builtinClassUsesQualifiedName() {
        checkRenderers(__kk_kclass_create(15, 0), expected: "class kotlin.Unit")
    }
}
