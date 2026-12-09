@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalFunctionParameterLeanTests {
    @Test(arguments: [false, true])
    func keepsNestedCommasInTypesAndDefaultCalls(inLambda: Bool) throws {
        let localFunction = """
        fun local(count: Int = choose(1, 2), values: Map<String, Pair<Int, String>>,): Int = count
        """
        let body = inLambda ? "val block = {\n\(localFunction)\n}" : localFunction
        let (ast, context) = try buildASTModule(
            from: "fun choose(first: Int, second: Int) = first\nfun host() {\n\(body)\n}",
            includeStdlib: false
        )
        #expect(context.errorDiagnostics.isEmpty)

        let parameters = try #require(ast.arena.exprs.compactMap { expression -> [ValueParamDecl]? in
            guard case let .localFunDecl(name, _, parameters, _, _, _, _, _, _) = expression,
                  context.interner.resolve(name) == "local"
            else {
                return nil
            }
            return parameters
        }.first)
        try #require(parameters.count == 2)
        #expect(parameters.map { context.interner.resolve($0.name) } == ["count", "values"])

        let defaultValue = try #require(parameters[0].defaultValue)
        guard case let .call(callee, _, arguments, _) = ast.arena.expr(defaultValue),
              case let .nameRef(calleeName, _) = ast.arena.expr(callee)
        else {
            Issue.record("Expected a call as the first parameter's default value")
            return
        }
        #expect(context.interner.resolve(calleeName) == "choose")
        #expect(arguments.count == 2)
        #expect(!parameters[1].hasDefaultValue)

        let parameterType = try #require(parameters[1].type)
        guard case let .named(path, typeArguments, _) = ast.arena.typeRef(parameterType),
              case let .invariant(nestedType)? = typeArguments.last,
              case let .named(nestedPath, nestedArguments, _) = ast.arena.typeRef(nestedType)
        else {
            Issue.record("Expected a nested generic type for the second parameter")
            return
        }
        #expect(path.map { context.interner.resolve($0) } == ["Map"])
        #expect(typeArguments.count == 2)
        #expect(nestedPath.map { context.interner.resolve($0) } == ["Pair"])
        #expect(nestedArguments.count == 2)
    }

    @Test
    func rejectsMissingClosingParenthesis() throws {
        let (ast, context) = try buildASTModule(
            from: "fun host() {\n    fun broken(first: Int = choose(1, 2), second: Int\n}",
            includeStdlib: false
        )

        #expect(context.diagnosticsWithCode("KSWIFTK-PARSE-0004").contains {
            $0.message == "Unterminated '(' group."
        })
        #expect(!ast.arena.exprs.contains {
            if case .localFunDecl = $0 { return true }
            return false
        })
    }
}
