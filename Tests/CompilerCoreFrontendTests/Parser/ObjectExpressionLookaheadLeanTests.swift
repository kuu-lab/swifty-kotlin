#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test
    func anonymousObjectBodiesStayWithTheirFunctions() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface Marker
        fun withSupertype() =
            object : Marker {}
        fun withoutSupertype() =
            object {}
        object Named : Marker {}
        """, includeStdlib: false)
        for name in ["withSupertype", "withoutSupertype"] {
            let function = try #require(firstFunDecl(named: name, in: ast, interner: ctx.interner))
            guard case let .expr(body, _) = function.body, case .objectLiteral = ast.arena.expr(body) else {
                Issue.record("Expected an anonymous object expression in \(name)")
                continue
            }
        }
        let objectNames = ast.files.flatMap(\.topLevelDecls).compactMap { id -> String? in
            guard case let .objectDecl(object)? = ast.arena.decl(id) else { return nil }
            return ctx.interner.resolve(object.name)
        }
        #expect(objectNames == ["Named"])
        #expect(ctx.diagnostics.diagnostics.isEmpty)
    }
}
#endif
