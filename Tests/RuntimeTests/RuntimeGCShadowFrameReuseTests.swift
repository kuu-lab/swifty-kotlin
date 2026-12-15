@testable import Runtime
import Dispatch
import Foundation
import RuntimeABI
import Testing

private final class PollFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
}

private final class ObservedDepths: @unchecked Sendable {
    var afterPush = 0
    var afterPop = 0
}

private func withDummyTypeInfo(_ body: (UnsafeRawPointer) -> Void) {
    let typeName = Array("Test.Type\0".utf8).map(CChar.init)
    let offsets: [UInt32] = [0]
    var emptyVtableEntry = UnsafeRawPointer(bitPattern: 0x1)!
    typeName.withUnsafeBufferPointer { nameBuffer in
        offsets.withUnsafeBufferPointer { offsetBuffer in
            withUnsafePointer(to: &emptyVtableEntry) { vtablePointer in
                var typeInfo = KTypeInfo(
                    fqName: nameBuffer.baseAddress!,
                    instanceSize: 0,
                    fieldCount: 0,
                    fieldOffsets: offsetBuffer.baseAddress!,
                    vtableSize: 0,
                    vtable: vtablePointer,
                    itable: nil,
                    gcDescriptor: nil
                )
                withUnsafePointer(to: &typeInfo) { body(UnsafeRawPointer($0)) }
            }
        }
    }
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeGCShadowFrameReuseTests {
    @Test func enrolledFrameReuseKeepsOuterSlotRootedAndBalancesDepth() {
        withDummyTypeInfo { typeInfo in
            let object = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(object)
            let flag = PollFlag()
            let ready = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            let finished = DispatchSemaphore(value: 0)
            let observed = ObservedDepths()

            DispatchQueue.global().async {
                __kk_gc_mutator_enter()
                kk_gc_shadow_push()
                kk_gc_shadow_set(0, object)
                for round in 0 ..< 20 {
                    for depth in 0 ..< 150 {
                        kk_gc_shadow_push()
                        kk_gc_shadow_set(0, depth)
                    }
                    if round == 0 { observed.afterPush = kk_gc_shadow_depth() }
                    for depth in 0 ..< 150 {
                        kk_gc_shadow_pop(depth, 0)
                        kk_gc_shadow_set(-1, depth)
                    }
                }
                observed.afterPop = kk_gc_shadow_depth()
                ready.signal()
                while !flag.isStopped { __kk_gc_safepoint() }
                release.wait()
                kk_gc_shadow_pop(0, 0)
                __kk_gc_mutator_leave()
                finished.signal()
            }
            #expect(ready.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            flag.stop()
            #expect(observed.afterPush == 151)
            #expect(observed.afterPop == 1)
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            release.signal()
            #expect(finished.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
        }
    }

    @Test func reusedFrameDoesNotKeepPreviousCallSlotsAlive() {
        withDummyTypeInfo { typeInfo in
            let object = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(object)
            let flag = PollFlag()
            let ready = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            let finished = DispatchSemaphore(value: 0)

            DispatchQueue.global().async {
                __kk_gc_mutator_enter()
                kk_gc_shadow_push()
                kk_gc_shadow_push()
                kk_gc_shadow_set(0, object)
                kk_gc_shadow_pop(0, 0)
                kk_gc_shadow_push()
                kk_gc_shadow_set(1, 7)
                ready.signal()
                while !flag.isStopped { __kk_gc_safepoint() }
                release.wait()
                kk_gc_shadow_pop(0, 0)
                kk_gc_shadow_pop(0, 0)
                __kk_gc_mutator_leave()
                finished.signal()
            }
            #expect(ready.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            flag.stop()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            release.signal()
            #expect(finished.wait(timeout: .now() + .seconds(5)) == .success)
        }
    }
}
