@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedSetIteratorTests {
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
