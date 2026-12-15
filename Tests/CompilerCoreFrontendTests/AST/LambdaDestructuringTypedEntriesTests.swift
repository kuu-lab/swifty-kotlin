#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LambdaDestructuringTypedEntriesTests {
    @Test(arguments: [4, 12])
    func typedGenericEntriesStayDestructured(entryCount: Int) throws {
        let names = (0 ..< entryCount).map { "p\($0)" }
        let entries = names.map { "\($0): Pair<Int, Int>" }.joined(separator: ", ")
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { (\(entries)) -> 0 }",
            includeStdlib: false
        )

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let destructured = ast.arena.exprs.compactMap { expr -> [String?]? in
            guard case let .destructuringDecl(declared, _, _, _) = expr else { return nil }
            return declared.map { $0.map { ctx.interner.resolve($0) } }
        }
        #expect(destructured == [names])
    }

    @Test
    func typedNameBasedEntriesKeepTheirProperties() throws {
        let names = (0 ..< 4).map { "p\($0)" }
        let properties = (0 ..< 4).map { "c\($0)" }
        let entries = zip(names, properties).map { "val \($0): Pair<Int, Int> = \($1)" }.joined(separator: ", ")
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { (\(entries)) -> 0 }",
            includeStdlib: false
        )

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let index = try #require(ast.arena.exprs.indices.first {
            if case .destructuringDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        let declaration = ExprID(rawValue: Int32(index))
        guard case let .destructuringDecl(declared, _, _, _) = ast.arena.expr(declaration) else {
            Issue.record("Expected a destructuring declaration")
            return
        }
        #expect(declared.map { $0.map { ctx.interner.resolve($0) } } == names)
        let layout = try #require(ast.arena.destructuringDeclLayout(for: declaration))
        #expect(layout.properties.map { $0.map { ctx.interner.resolve($0) } } == properties)
    }
}
#endif
