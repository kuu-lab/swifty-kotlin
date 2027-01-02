@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LocalTailrecSnapshotTests {
    @Test
    func localDeclarationsKeepTailrecThroughLegacyDecodeAndRemapping() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        fun probe() {
            tailrec fun loop(n: Int): Int = if (n == 0) 0 else loop(n - 1)
            fun plain(n: Int): Int = n
        }
        """.utf8))
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError)
        let arena = try #require(ctx.ast?.arena)
        let data = try JSONEncoder().encode(arena.snapshot())
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(legacy["localTailrecFunctionExpressions"] == nil)
        legacy["localTailrecFunctionExpressions"] = []
        let snapshot = try JSONDecoder().decode(
            ASTArenaSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy)
        )
        let restored = ASTArena(snapshot: snapshot)
        _ = restored.appendFileSnapshot(snapshot, sharedStringCount: ctx.interner.snapshotValues().count, addedStrings: [])
        let flags = restored.exprs.compactMap { expression -> Bool? in
            guard case let .localFunDecl(_, _, _, _, _, _, _, _, isTailrec) = expression else { return nil }
            return isTailrec
        }
        #expect(flags == [true, false, true, false])
    }
}
