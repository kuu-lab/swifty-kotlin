#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension ASTModelsTests {
    @Test
    func snapshotAndRestoredArenasOwnIndependentCopiesAfterMutation() {
        let arena = ASTArena()
        let interner = StringInterner()
        let range = makeRange(start: 1, end: 5)
        let id = arena.appendExpr(.intLiteral(1, range))
        let original = interner.intern("original")
        arena.setLoopLabel(original, for: id)
        arena.markExplicitCall(id)
        let snapshot = arena.snapshot()
        let restored = ASTArena(snapshot: snapshot)

        _ = arena.appendExpr(.intLiteral(2, range))
        arena.setLoopLabel(interner.intern("updated"), for: id)
        restored.markInfixCall(id)
        #expect(snapshot.expressions.count == 1)
        #expect(snapshot.loopLabels[id] == original)
        #expect(snapshot.explicitCallExpressions == [id])
        #expect(snapshot.infixCallExpressions.isEmpty)
        #expect(restored.exprs.count == 1)
        #expect(restored.loopLabel(for: id) == original)
        #expect(restored.isExplicitCall(id))
        #expect(restored.isInfixCall(id))
        #expect(!arena.isInfixCall(id))
    }

    @Test
    func importEncodingOmitsMissingAliasAndReadsLegacyWildcardDefault() throws {
        let name = StringInterner().intern("sample")
        let decl = ImportDecl(range: makeRange(start: 1, end: 7), path: [name], isWildcard: true)
        let data = try JSONEncoder().encode(decl)
        var encoded = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(encoded.keys) == ["range", "path", "isWildcard"])
        #expect(encoded["isWildcard"] as? Bool == true)
        encoded.removeValue(forKey: "isWildcard")
        let legacy = try JSONDecoder().decode(ImportDecl.self, from: JSONSerialization.data(withJSONObject: encoded))
        #expect(legacy.path == [name])
        #expect(legacy.alias == nil)
        #expect(!legacy.isWildcard)
    }
}
#endif
