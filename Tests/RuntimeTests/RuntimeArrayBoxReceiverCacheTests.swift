@testable import Runtime
import Dispatch
import Foundation
import RuntimeCAtomics
import Testing

private final class RawHandle: @unchecked Sendable {
    var value = 0
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeArrayBoxReceiverCacheTests {
    @Test func cachedReceiverIsRejectedAfterRelease() {
        let array = kk_array_new(2)
        _ = kk_array_set(array, 0, 11, nil)
        #expect(kk_array_get_inbounds(array, 0) == 11)
        #expect(runtimeArrayBox(from: array) != nil)
        let epoch = kkrt_atomic_word_load(runtimePointerSetRemovalEpoch)
        #expect(kk_object_release(array) == 1)
        #expect(kkrt_atomic_word_load(runtimePointerSetRemovalEpoch) > epoch)
        #expect(runtimeArrayBox(from: array) == nil)
    }

    @Test func warmReceiverIsServedFromTheCacheUntilARemoval() {
        let array = kk_array_new(1)
        let other = kk_array_new(1)
        #expect(runtimeCachedArrayBox(array) == nil)
        let epoch = kkrt_atomic_word_load(runtimePointerSetRemovalEpoch)
        _ = kk_array_set(array, 0, 3, nil)
        if kkrt_atomic_word_load(runtimePointerSetRemovalEpoch) == epoch {
            #expect(runtimeCachedArrayBox(array).map { Unmanaged.passUnretained($0).toOpaque() }
                == UnsafeMutableRawPointer(bitPattern: array))
        }
        #expect(kk_object_release(other) == 1)
        #expect(runtimeCachedArrayBox(array) == nil)
        #expect(runtimeArrayBox(from: array) != nil)
        #expect(kk_object_release(array) == 1)
    }

    @Test func receiversSharingACacheWayResolveToTheirOwnBoxes() {
        let arrays = (0 ..< 16).map { index -> Int in
            let array = kk_array_new(1)
            _ = kk_array_set(array, 0, index, nil)
            return array
        }
        for _ in 0 ..< 3 {
            for (index, array) in arrays.enumerated() {
                #expect(kk_array_get_inbounds(array, 0) == index)
                #expect(runtimeArrayBox(from: array).map { Unmanaged.passUnretained($0).toOpaque() }
                    == UnsafeMutableRawPointer(bitPattern: array))
            }
        }
        for array in arrays { #expect(kk_object_release(array) == 1) }
    }

    @Test func releaseOnAnotherThreadInvalidatesThisThreadsCache() {
        let handle = RawHandle()
        handle.value = kk_array_new(1)
        #expect(runtimeArrayBox(from: handle.value) != nil)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            #expect(runtimeArrayBox(from: handle.value) != nil)
            #expect(kk_object_release(handle.value) == 1)
            done.signal()
        }
        #expect(done.wait(timeout: .now() + .seconds(5)) == .success)
        #expect(runtimeArrayBox(from: handle.value) == nil)
    }

    @Test func unregisteredRawValuesAreNeverServedFromTheCache() {
        let list = runtimeMakeListRaw([1, 2])
        #expect(runtimeArrayBox(from: list) == nil)
        #expect(runtimeArrayBox(from: list) == nil)
        #expect(runtimeArrayBox(from: 12_345) == nil)
        #expect(kk_object_release(list) == 1)
    }
}
