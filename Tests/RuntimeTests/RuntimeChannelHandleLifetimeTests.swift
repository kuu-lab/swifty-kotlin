@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeChannelHandleLifetimeTests {
    @Test func channelLookupKeepsOwnerAliveButRejectsUnregisteredHandle() {
        let raw = kk_channel_create(1)
        var retained = runtimeChannelHandleObject(from: raw)
        weak var observed: RuntimeChannelHandle? = retained
        #expect(retained != nil)
        #expect(runtimeReleaseObject(raw))
        #expect(observed != nil)
        withExtendedLifetime(retained) {
            #expect(runtimeChannelHandleObject(from: raw) == nil)
        }
        retained = nil
        #expect(observed == nil)
    }

    @Test func arrayElementReadRequiresRegisteredArrayAndValidIndex() throws {
        let raw = kk_array_new(2)
        _ = kk_array_set(raw, 0, 11, nil)
        _ = kk_array_set(raw, 1, 22, nil)
        let retained = try #require(resolveRuntimeHandle(raw, as: RuntimeArrayBox.self))
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: 0) == 11)
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: 1) == 22)
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: -1) == 0)
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: 2) == 0)
        #expect(runtimeReleaseObject(raw))
        // Hold the actual array alive; registry validation, not accidental
        // dereference of freed memory, must reject the old handle.
        withExtendedLifetime(retained) {
            #expect(runtimeReadArrayElement(arrayRaw: raw, index: 0) == 0)
            #expect(runtimeReadArrayElement(arrayRaw: raw, index: 1) == 0)
            #expect(retained[0] == 11)
            #expect(retained[1] == 22)
        }
    }

    @Test func registeredLookupsRejectNullWrongTypeAndTaggedPrimitive() throws {
        let wrong = registerRuntimeObject(RuntimeStringBox("not a channel or array"))
        defer { _ = runtimeReleaseObject(wrong) }
        let tagged = kk_box_int(12_345)
        defer { _ = runtimeReleaseObject(tagged) }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            #expect(runtimeChannelHandleObject(from: raw) == nil)
            #expect(runtimeReadArrayElement(arrayRaw: raw, index: 0) == 0)
        }
    }
}
