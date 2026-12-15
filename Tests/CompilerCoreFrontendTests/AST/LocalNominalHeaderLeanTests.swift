@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalNominalHeaderLeanTests {
    @Test
    func functionAndLambdaBuildLocalNominalsAndKeepExpressionFallbacks() throws {
        let (ast, context) = try buildASTModule(from: """
        annotation class Marker(val value: Int)

        fun f() {
            @Marker((1 + 2))
            open class Local
            companion@ while (false) {}
            val value = object {}
            val lambda = {
                class InLambda
                val nested = object {}
                1
            }
        }
        """, includeStdlib: false)

        let localClasses = ast.arena.exprs.compactMap { expression -> ClassDecl? in
            guard case let .localNominalDecl(declID, _) = expression,
                  case let .classDecl(declaration)? = ast.arena.decl(declID)
            else { return nil }
            return declaration
        }
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(Set(localClasses.map { context.interner.resolve($0.name) }) == ["Local", "InLambda"])
        let local = try #require(localClasses.first { context.interner.resolve($0.name) == "Local" })
        #expect(local.annotations.map(\.name) == ["Marker"])
        #expect(ast.arena.exprs.contains {
            guard case let .whileExpr(_, _, label?, _) = $0 else { return false }
            return context.interner.resolve(label) == "companion"
        })
        #expect(ast.arena.exprs.filter {
            if case .objectLiteral = $0 { return true }
            return false
        }.count == 2)
    }

    @Test(arguments: [
        ("interface Local", "KSWIFTK-SEMA-0429"),
        ("fun interface Local", "KSWIFTK-SEMA-0429"),
        ("companion object Local", "KSWIFTK-SEMA-0401"),
    ])
    func localInterfaceAndCompanionObjectKeepTheirDiagnostics(statement: String, code: String) throws {
        let (_, context) = try buildASTModule(from: "fun f() { \(statement) {} }", includeStdlib: false)
        #expect(context.errorDiagnostics.map(\.code) == [code])
    }
}
