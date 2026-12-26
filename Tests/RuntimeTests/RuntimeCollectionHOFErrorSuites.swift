#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

@Suite(.serialized)
struct RuntimeCollectionChunkedTests {
    @Test
    func testChunkedRejectsNonPositiveSizes() {
        let source = makeList([1, 2, 3])

        for size in [0, -2] {
            var thrown = 0
            let result = kk_list_bridge_chunked(source, size, &thrown)

            #expect(result == runtimeExceptionCaughtSentinel)
            let throwable = throwableBox(from: thrown)
            #expect(throwable?.exceptionFQName == "kotlin.IllegalArgumentException")
            #expect(throwable?.message == "size \(size) must be greater than zero.")
        }
    }

    @Test
    func testChunkedTransformRejectsNonPositiveSizesBeforeInvokingTransform() {
        let source = makeList([1, 2, 3])

        for size in [0, -2] {
            var thrown = 0
            let result = kk_list_bridge_chunked_transform(source, size, 0, 0, &thrown)

            #expect(result == runtimeExceptionCaughtSentinel)
            let throwable = throwableBox(from: thrown)
            #expect(throwable?.exceptionFQName == "kotlin.IllegalArgumentException")
            #expect(throwable?.message == "size \(size) must be greater than zero.")
        }
    }

    private func makeList(_ elements: [Int]) -> Int {
        let arrayRaw = kk_array_new(elements.count)
        for (index, value) in elements.enumerated() {
            var thrown = 0
            _ = kk_array_set(arrayRaw, index, value, &thrown)
            #expect(thrown == 0)
        }
        return kk_list_of(arrayRaw, elements.count)
    }
}

private let exceptionID = 12345

private let lambdaThatThrows: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
    outThrown?.pointee = exceptionID
    return 0
}

@Suite(.serialized)
struct RuntimeCollectionHOFThrowTests {
    @Test
    func testListForEachThrows() {
        let array = kk_array_new(1)
        var thrown = 0
        _ = kk_array_set(array, 0, 1, &thrown)
        let list = kk_list_of(array, 1)

        var outThrown = 0
        let result = kk_list_forEach(list, unsafeBitCast(lambdaThatThrows, to: Int.self), 0, &outThrown)

        #expect(outThrown == exceptionID)
        #expect(result == runtimeExceptionCaughtSentinel)
    }
}
#endif
