#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension PropertyAccessorParsingTests {
    @Test(arguments: ["get(1) { 2 }", "this.get() { 2 }", "peer?.get() { 2 }"], [" ", "; "])
    func inlineGetterRetainsTrailingLambdaOnGetCall(expression: String, separator: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        class C {
            val peer: C? = null
            fun get(block: () -> Int): Int = block()
            fun get(value: Int, block: () -> Int): Int = value + block()
            var value: Int? get() = \(expression)\(separator)set(v) {}
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "value", ofClass: "C", in: ast, interner: ctx.interner))
        guard case let .expr(id, _) = property.getter?.body else {
            Issue.record("Expected an expression getter")
            return
        }
        let arguments: [CallArgument]
        switch ast.arena.expr(id) {
        case let .call(_, _, args, _), let .memberCall(_, _, _, args, _), let .safeMemberCall(_, _, _, args, _):
            arguments = args
        default:
            Issue.record("Expected the getter body to retain the call")
            return
        }
        let lambda = try #require(arguments.last)
        guard case .lambdaLiteral = ast.arena.expr(lambda.expr) else {
            Issue.record("Expected the trailing lambda to belong to the call")
            return
        }
        guard case .block = property.setter?.body else {
            Issue.record("Expected a separate setter block")
            return
        }
    }

    @Test
    func getterDeclarationRejectsParameters() throws {
        let (_, ctx) = try buildASTModule(from: """
        class C {
            val value: Int get(unused: Int): Int = 1
        }
        """, includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-0031", severity: .error).count == 1)
    }

    @Test(arguments: ["= 1", "{ return 1 }"], [" ", "; "])
    func inlineSetterEndsAtGetterWithExplicitReturnType(getterBody: String, separator: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        class C {
            fun set(v: Int) {}
            var value: Int set(v) = this.set(v)\(separator)get(): Int \(getterBody)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "value", ofClass: "C", in: ast, interner: ctx.interner))
        guard case let .expr(id, _) = property.setter?.body,
              case let .memberCall(_, callee, _, args, _) = ast.arena.expr(id)
        else {
            Issue.record("Expected the setter body to retain the call")
            return
        }
        #expect(ctx.interner.resolve(callee) == "set")
        #expect(args.count == 1)
        let getter = try #require(property.getter)
        let returnType = try #require(getter.returnType.flatMap { ast.arena.typeRef($0) })
        guard case let .named(path, _, _) = returnType else {
            Issue.record("Expected the explicit getter return type")
            return
        }
        #expect(path.map(ctx.interner.resolve) == ["Int"])
        switch (getterBody.first, getter.body) {
        case ("=", .expr), ("{", .block): break
        default: Issue.record("Expected the getter's own body")
        }
    }
}
#endif
