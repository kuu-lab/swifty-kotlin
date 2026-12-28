@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeStringHandleResolutionTests {
    @Test func registeredStringExtractionKeepsStrongReferenceAcrossUnregistration() throws {
        let raw = registerRuntimeObject(RuntimeStringBox("A😀Z"))
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: raw))
        var retained = extractStringBox(from: pointer)
        weak var observed: RuntimeStringBox? = retained
        #expect(retained?.value == "A😀Z")
        #expect(extractString(from: pointer) == "A😀Z")
        #expect(runtimeStringOrBuilderUTF16Units(from: raw) == [0x41, 0xD83D, 0xDE00, 0x5A])

        // Keep the actual object alive while proving registry membership still
        // controls subsequent extraction. No freed address is dereferenced.
        #expect(runtimeReleaseObject(raw))
        #expect(observed != nil)
        withExtendedLifetime(retained) {
            #expect(extractStringBox(from: pointer) == nil)
            #expect(extractString(from: pointer) == nil)
            #expect(runtimeStringOrBuilderUTF16Units(from: raw) == nil)
            #expect(retained?.utf16CodeUnits == [0x41, 0xD83D, 0xDE00, 0x5A])
        }
        retained = nil
        #expect(observed == nil)
    }

    @Test func stringExtractionRejectsNullWrongTypeAndTaggedPrimitive() throws {
        let wrong = registerRuntimeObject(RuntimeListBox(elements: []))
        defer { _ = runtimeReleaseObject(wrong) }
        // Outside the primitive identity-cache range; this test owns its handle.
        let tagged = kk_box_int(12_345)
        defer { _ = runtimeReleaseObject(tagged) }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))

        #expect(extractStringBox(from: nil) == nil)
        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            #expect(extractStringBox(from: UnsafeMutableRawPointer(bitPattern: raw)) == nil)
            #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) == nil)
            #expect(runtimeStringOrBuilderUTF16Units(from: raw) == nil)
        }
    }
}
