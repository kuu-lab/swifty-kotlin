#if canImport(Testing)
import Testing
@testable import Runtime

// `kotlin.text.StringBuilder` is a pure-Kotlin stdlib class; its behavior is
// covered by executed Kotlin tests (BundledStdlibExecutionTests+StringBuilder*).
// The remaining `__kk_string_builder_*` symbols are the compiler-internal
// concatenation buffer used by synthesized data-class / Lombok toString().
@Suite(.serialized)
struct RuntimeStringBuilderTests {
    @Test
    func testFlatConstructorAndFlatAppendUseFlattenedStringFields() {
        let builder = withFlatString("ab") { data, length, byteCount, hash in
            __kk_string_builder_new_from_string_flat(data, length, byteCount, hash)
        }

        let returned = withFlatString("cd") { data, length, byteCount, hash in
            __kk_string_builder_append_obj_flat(builder, data, length, byteCount, hash)
        }

        #expect(returned == builder)
        #expect(runtimeTestStringValue(__kk_string_builder_toString(builder)) == "abcd")
    }

    @Test
    func testAppendObjRendersValuesAndNull() {
        let buffer = makeBuffer("")

        let returned = __kk_string_builder_append_obj(buffer, makeRuntimeString("A"))
        _ = __kk_string_builder_append_obj(buffer, runtimeNullSentinelInt)
        _ = __kk_string_builder_append_obj_flat(buffer, nil, 0, 0, 0)
        _ = __kk_string_builder_append_obj(buffer, makeRuntimeString("B"))

        #expect(returned == buffer)
        #expect(runtimeTestStringValue(__kk_string_builder_toString(buffer)) == "AnullnullB")
    }

    @Test
    func testBufferPreservesSupplementaryAndLoneSurrogateUnits() {
        let buffer = makeBuffer("a😀")
        let lone = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits([0xD800]))
        _ = __kk_string_builder_append_obj(buffer, lone)

        #expect(runtimeStringUTF16CodeUnits(__kk_string_builder_toString(buffer)) == [0x61, 0xD83D, 0xDE00, 0xD800])
    }

    // KSP-817: runtime-backed String values must expose the same CharSequence
    // method and property slots as source-defined implementations.
    @Test
    func testCharSequenceItableRegistrationForRuntimeStrings() {
        let string = makeRuntimeString("hello")
        let interfaceTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.CharSequence"))
        let getRaw = kk_itable_lookup_dynamic(string, interfaceTypeID, 0)
        let subSequenceRaw = kk_itable_lookup_dynamic(string, interfaceTypeID, 1)
        let lengthRaw = kk_itable_lookup_dynamic(string, interfaceTypeID, 2)
        #expect(getRaw != 0)
        #expect(subSequenceRaw != 0)
        #expect(lengthRaw != 0)

        let get = unsafeBitCast(getRaw, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let length = unsafeBitCast(lengthRaw, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let subSequence = unsafeBitCast(
            subSequenceRaw,
            to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
        )

        var thrown = 0
        #expect(get(string, 1, &thrown) == 101)
        #expect(length(string, &thrown) == 5)
        #expect(runtimeTestStringValue(subSequence(string, 1, 5, &thrown)) == "ello")
        #expect(thrown == 0)

        let empty = makeRuntimeString("")
        #expect(length(empty, &thrown) == 0)
        #expect(runtimeTestStringValue(subSequence(empty, 0, 0, &thrown)) == "")
        #expect(thrown == 0)

        var invalidRangeThrown = 0
        _ = subSequence(string, 2, 1, &invalidRangeThrown)
        #expect(invalidRangeThrown != 0)

        let emoji = makeRuntimeString("🥦")
        #expect(get(emoji, 0, &thrown) == 55358)
        #expect(get(emoji, 1, &thrown) == 56678)
        #expect(thrown == 0)
    }

    // KSP-817: temporary String boxes created through the low-level UTF-8
    // constructor must also participate in CharSequence.length dispatch.
    @Test
    func testUTF8StringConstructorRegistersCharSequenceItable() {
        let bytes = Array("window".utf8)
        let raw = bytes.withUnsafeBufferPointer { buffer in
            Int(bitPattern: kk_string_from_utf8(buffer.baseAddress!, Int32(buffer.count)))
        }
        let interfaceTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.CharSequence"))
        let getterRaw = kk_itable_lookup_dynamic(raw, interfaceTypeID, 2)

        #expect(getterRaw != 0)

        let getter = unsafeBitCast(
            getterRaw,
            to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        var thrown = 0
        #expect(getter(raw, &thrown) == 6)
        #expect(thrown == 0)
    }

    private func makeRuntimeString(_ value: String) -> Int {
        registerRuntimeObject(RuntimeStringBox(value))
    }

    private func makeBuffer(_ value: String) -> Int {
        withFlatString(value) { data, length, byteCount, hash in
            __kk_string_builder_new_from_string_flat(data, length, byteCount, hash)
        }
    }

    private func withFlatString<T>(
        _ value: String,
        _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> T
    ) -> T {
        Array(value.utf8).withUnsafeBufferPointer { buffer in
            body(buffer.baseAddress, value.unicodeScalars.count, value.utf8.count, 0)
        }
    }
}
#endif
