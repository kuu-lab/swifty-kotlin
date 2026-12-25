@testable import Runtime
import Testing

// Normal source-defined Iterable.iterator implementations, using the same
// registered interface call ABI used by generated source classes.
private let sourceSetIterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in
    kk_list_iterator(registerRuntimeObject(RuntimeSetBox(elements: [9, 7])))
}
private let sourceSetIteratorFailure: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, outThrown in
    runtimeSetThrown(outThrown, runtimeAllocateIllegalStateException(message: "custom iterator"))
    return 0
}

private func makeSourceSet(
    iterator: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
) -> Int {
    let receiver = kk_object_new(0, 0)
    let iterableID = Int(runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable"))
    _ = kk_object_register_itable_iface(receiver, iterableID, 0)
    _ = kk_object_register_itable_method(receiver, 0, 0, unsafeBitCast(iterator, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedSetIteratorTests {
    @Test
    func checkedIteratorUsesSourceImplementationAndPropagatesException() {
        let custom = makeSourceSet(iterator: sourceSetIterator)
        var thrown = 0
        let cursor = kk_set_iterator_checked(custom, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 9)
        #expect(thrown == 0)
        #expect(kk_iterator_next(cursor, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) == 0)

        let failing = makeSourceSet(iterator: sourceSetIteratorFailure)
        #expect(kk_set_iterator_checked(failing, &thrown) == 0)
        #expect(thrown != 0)
    }

    @Test
    func checkedIteratorPreservesBuiltinSetOrder() throws {
        let set = registerRuntimeObject(RuntimeSetBox(elements: [7, 19]))
        var thrown = 0
        let cursor = kk_set_iterator_checked(set, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) != 0)
        #expect(kk_iterator_next(cursor, &thrown) == 7)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) != 0)
        #expect(kk_iterator_next(cursor, &thrown) == 19)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(cursor) == 0)
    }
}
