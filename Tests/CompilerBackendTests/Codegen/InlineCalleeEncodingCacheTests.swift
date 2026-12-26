#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct InlineCalleeEncodingCacheTests {
    @Test
    func repeatedCalleesPreserveExactUTF8Spellings() {
        let interner = StringInterner()
        let spellings = ["callee", "", "\u{00E9}", "e\u{0301}", "\u{212B}", "A\u{030A}", "日本語", "😀", "a\0b"]
        let ids = spellings.map(interner.intern)
        // Swift String equality alone is not a safe cache key here.
        #expect(spellings[2] == spellings[3])
        #expect(ids[2] != ids[3])
        #expect(ids[4] != ids[5])
        var cache = CodegenPhase.InlineCalleeEncodingCache(interner: interner)
        for _ in 0..<3 {
            for (id, spelling) in zip(ids, spellings) {
                #expect(cache.encode(id) == Data(spelling.utf8).base64EncodedString())
            }
        }
    }

    @Test
    func cacheIsBoundToItsInternerAndDoesNotRememberUnknownIDs() {
        let interner = StringInterner()
        let other = StringInterner()
        var cache = CodegenPhase.InlineCalleeEncodingCache(interner: interner)
        var otherCache = CodegenPhase.InlineCalleeEncodingCache(interner: other)
        let otherID = other.intern("second")
        #expect(cache.encode(otherID).isEmpty)
        let id = interner.intern("first")
        #expect(id == otherID)
        #expect(cache.encode(id) == Data("first".utf8).base64EncodedString())
        #expect(otherCache.encode(otherID) == Data("second".utf8).base64EncodedString())
        for index in 0..<4100 {
            let spelling = "callee\(index)"
            #expect(cache.encode(interner.intern(spelling)) == Data(spelling.utf8).base64EncodedString())
        }
        #expect(cache.encode(id) == Data("first".utf8).base64EncodedString())
    }
}
#endif
