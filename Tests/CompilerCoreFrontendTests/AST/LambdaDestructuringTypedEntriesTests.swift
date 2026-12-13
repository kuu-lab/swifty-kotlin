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
}
#endif
