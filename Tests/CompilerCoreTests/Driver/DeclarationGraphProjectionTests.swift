#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct DeclarationGraphProjectionTests {
    @Test
    func mixedTopLevelDeclarationProjectionPreservesKindsOrdinalsAndHashes() throws {
        let source = """
        package graph
        interface I {}
        object O : I {}
        class C {}
        typealias Alias = C
        val value: Int = 1
        enum class E { Red, Blue }
        fun pick(x: Int): Int { return x + value }
        fun pick(x: Long): Long { return x }
        """
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let path = root.appendingPathComponent("mixed.kt").path
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try LoadSourcesPhase().run(ctx)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        let ast = try #require(ctx.ast)
        let graph = DeclarationGraphBuilder.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        let wholeNames = ["I", "O", "C", "Alias", "value", "E"]
        let qualified = wholeNames.map { "graph.\($0)#0" } + ["graph.pick#0", "graph.pick#1"]
        let names = Set(graph.units.keys.map { $0.components(separatedBy: "::").last ?? "" })
        #expect(names == Set(qualified))
        #expect(graph.units.count == qualified.count) // nested enum entries do not become top-level units
        func unit(_ suffix: String) throws -> DeclarationUnit {
            try #require(graph.units.values.first { $0.id.hasSuffix(suffix) })
        }
        for name in wholeNames {
            let value = try unit("graph.\(name)#0")
            #expect(value.signatureHash == value.bodyHash)
        }
        for ordinal in [0, 1] {
            let function = try unit("graph.pick#\(ordinal)")
            #expect(function.signatureHash != function.bodyHash)
        }
        let first = try unit("graph.pick#0")
        let value = try unit("graph.value#0")
        #expect(first.references.contains(value.id))
    }
}
#endif
