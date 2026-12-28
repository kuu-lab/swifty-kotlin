#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension ObjectLiteralAccessorCallTests {
    @Test
    func delegateLambdaBodyReusesParsedArgumentIDs() throws {
        let (ast, ctx) = try buildASTModule(from: """
        val ordinary by factory({ p -> p })
        fun main() {
            val item = object {
                val qualified by receiver.factory({ p -> p })
                val withoutLambda by factory(1)
            }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let properties = ast.arena.decls.compactMap { decl -> PropertyDecl? in
            guard case let .propertyDecl(property) = decl else { return nil }
            return property
        }
        for name in ["ordinary", "qualified"] {
            let property = try #require(properties.first { ctx.interner.resolve($0.name) == name })
            let delegate = try #require(property.delegateExpression)
            let arguments: [CallArgument]
            switch ast.arena.expr(delegate) {
            case let .call(_, _, args, _), let .memberCall(_, _, _, args, _):
                arguments = args
            default:
                Issue.record("Expected delegate call")
                continue
            }
            let argument = try #require(arguments.last)
            guard case let .lambdaLiteral(params, bodyID, _, _) = ast.arena.expr(argument.expr),
                  let expression = ast.arena.expr(bodyID)
            else {
                Issue.record("Expected parsed lambda")
                continue
            }
            #expect(params.map { ctx.interner.resolve($0) } == ["p"])
            #expect(property.delegateBodyParams == params)
            if case let .blockExpr(statements, trailing, range) = expression {
                #expect(property.delegateBody == .block(statements + (trailing.map { [$0] } ?? []), range))
            } else {
                let range = try #require(ast.arena.exprRange(bodyID))
                #expect(property.delegateBody == .expr(bodyID, range))
            }
        }
        let withoutLambda = try #require(properties.first { ctx.interner.resolve($0.name) == "withoutLambda" })
        #expect(withoutLambda.delegateExpression != nil)
        #expect(withoutLambda.delegateBody == nil)
        #expect(withoutLambda.delegateBodyParams.isEmpty)
    }
}
#endif
