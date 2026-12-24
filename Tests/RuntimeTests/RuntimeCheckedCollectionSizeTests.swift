@testable import Runtime
import Testing

private let collectionSizeTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Collection")

// Mirrors the compiler's C ABI for an ordinary Collection<Int>.size getter.
private let collectionSizeGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in 7 }
private let collectionSizeThrowingGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 99
}

private func makeSizeCollection(
    _ getter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
    exception: Int = 0
) -> Int {
    let receiver = kk_object_new(1, 0)
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
    }
    _ = kk_object_register_itable_iface(receiver, Int(collectionSizeTypeID), 0)
    _ = kk_object_register_itable_method(receiver, 0, 4, unsafeBitCast(getter, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedCollectionSizeTests {
    @Test
    func successfulReadsUseSameSizesAndClearThrowChannel() {
        var thrown = 99
        let list = runtimeMakeListRaw([1, 2])
        let custom = makeSizeCollection(collectionSizeGetter)
        #expect(kk_collection_size(list) == 2)
        #expect(kk_collection_size_checked(list, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_collection_size(custom) == 7)
        thrown = 99
        #expect(kk_collection_size_checked(custom, &thrown) == 7)
        #expect(thrown == 0)
    }

    @Test
    func checkedSizeForwardsOriginalGetterException() {
        let exception = runtimeAllocateException(message: "size")
        let receiver = makeSizeCollection(collectionSizeThrowingGetter, exception: exception)
        var thrown = 0
        #expect(kk_collection_size_checked(receiver, &thrown) == 0)
        #expect(thrown == exception)
    }
}
