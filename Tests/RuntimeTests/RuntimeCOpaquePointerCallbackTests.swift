@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.all))
struct RuntimeCOpaquePointerCallbackTests {
    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?) -> Void

    @Test
    func callbackReceivesAddressAndLeavesStableRefOwnedByCaller() {
        let callback: Callback = { address in
            let pointer = kk_copaque_pointer_new(Int(bitPattern: address))
            defer { _ = runtimeReleaseObject(pointer) }
            let target = kk_stable_ref_deref(pointer)
            if target != runtimeNullSentinelInt {
                UnsafeMutablePointer<Int>(bitPattern: target)?.pointee += 1
            }
        }
        let handle = kk_long_to_cpointer(
            unsafeBitCast(callback, to: Int.self), nominalTypeToken(for: "kotlinx.cinterop.CFunction")
        )
        defer { _ = runtimeReleaseObject(handle) }
        var count = 0
        withUnsafeMutablePointer(to: &count) { value in
            let raw = Int(bitPattern: value)
            let stable = kk_stable_ref_create(raw)
            defer { _ = runtimeReleaseObject(stable) }
            var thrown = 0
            for _ in 0 ..< 2 {
                _ = kk_function_invoke(handle, stable, &thrown)
                #expect(thrown == 0)
                #expect(kk_stable_ref_deref(stable) == raw)
            }
            #expect(kk_stable_ref_dispose(stable) == raw)
            #expect(kk_stable_ref_deref(stable) == runtimeNullSentinelInt)
        }
        #expect(count == 2)
    }

    @Test
    func invalidPointerAndArgumentShapesDoNotEnterTheCallback() {
        let callback: Callback = { _ in Issue.record("Unexpected C callback") }
        let address = unsafeBitCast(callback, to: Int.self)
        let type = nominalTypeToken(for: "kotlinx.cinterop.CFunction")
        let function = kk_long_to_cpointer(address, type)
        let data = kk_long_to_cpointer(address, nominalTypeToken(for: "kotlinx.cinterop.ByteVar"))
        let untyped = kk_cpointer_new(address)
        let empty = kk_cpointer_new(0)
        let nullFunction = kk_cpointer_reinterpret(empty, type)
        let pointer = kk_copaque_pointer_new(123)
        defer {
            for handle in [function, data, untyped, empty, nullFunction, pointer] {
                _ = runtimeReleaseObject(handle)
            }
        }
        for (fn, arg) in [(function, data), (data, pointer), (untyped, pointer), (nullFunction, pointer)] {
            var thrown = 0
            _ = kk_function_invoke(fn, arg, &thrown)
            #expect(thrown != 0)
            _ = runtimeReleaseObject(thrown)
        }
    }
}
