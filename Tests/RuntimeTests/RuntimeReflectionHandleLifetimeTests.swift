@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeReflectionHandleLifetimeTests {
    @Test(arguments: [true, false])
    func propertyFlagsRetainValidatedStubUntilLastOwnerDrops(isLateinit: Bool) {
        // Independent registered stubs, not cached property identities.
        let raw = registerRuntimeObject(RuntimeKPropertyStub(
            name: 0, returnType: 0, isLateinit: isLateinit, isConst: !isLateinit
        ))
        var retained = runtimeReflectionObject(from: raw, as: RuntimeKPropertyStub.self)
        weak var observed: RuntimeKPropertyStub? = retained
        #expect(retained?.isLateinit == isLateinit)
        #expect(retained?.isConst == !isLateinit)
        #expect(kk_kproperty_stub_is_lateinit(raw) == (isLateinit ? 1 : 0))
        #expect(kk_kproperty_stub_is_const(raw) == (isLateinit ? 0 : 1))
        #expect(runtimeReleaseObject(raw))
        #expect(observed != nil)

        withExtendedLifetime(retained) {
            // The object remains alive, but its old handle is not registered.
            #expect(runtimeReflectionObject(from: raw, as: RuntimeKPropertyStub.self) == nil)
            #expect(kk_kproperty_stub_is_lateinit(raw) == 0)
            #expect(kk_kproperty_stub_is_const(raw) == 0)
            #expect(retained?.isLateinit == isLateinit)
            #expect(retained?.isConst == !isLateinit)
        }
        retained = nil
        #expect(observed == nil)
    }

    @Test func reflectionLookupRejectsWrongTypeAndNormalizesTaggedHandle() throws {
        let wrong = registerRuntimeObject(RuntimeStringBox("not a property"))
        defer { _ = runtimeReleaseObject(wrong) }
        let tagged = kk_box_int(12_345)
        defer { _ = runtimeReleaseObject(tagged) }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))

        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            #expect(runtimeReflectionObject(from: raw, as: RuntimeKPropertyStub.self) == nil)
            #expect(kk_kproperty_stub_is_lateinit(raw) == 0)
            #expect(kk_kproperty_stub_is_const(raw) == 0)
        }
        let value = try #require(runtimeReflectionObject(from: tagged, as: RuntimeIntBox.self))
        #expect(value.value == 12_345)
    }
}
