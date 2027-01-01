@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct CollectionCallFixture {
    let ctx: CompilationContext
    let ast: ASTModule
    let sema: SemaModule

    init(_ source: String) throws {
        let context = try semaContext(from: source, includeStdlib: true)
        ctx = context
        ast = try #require(context.ast)
        sema = try #require(context.sema)
    }

    func path(_ name: String) -> [InternedString] {
        name.split(separator: ".").map { ctx.interner.intern(String($0)) }
    }

    func nominal(_ name: String, _ arguments: [TypeArg] = []) throws -> TypeID {
        let symbol = try #require(sema.symbols.lookupNominal(fqName: path(name)))
        return sema.types.make(.classType(sema.types.classType(for: symbol, arguments: arguments)))
    }

    func typeParameters(of signature: FunctionSignature) -> [TypeID] {
        signature.typeParameterSymbols.map { sema.types.make(.typeParam(TypeParamType(symbol: $0))) }
    }

    func function(_ parameters: [TypeID], returning result: TypeID) -> TypeID {
        sema.types.make(.functionType(FunctionType(params: parameters, returnType: result)))
    }

    func memberCall(_ name: String) throws -> (id: ExprID, receiver: ExprID, arguments: [ExprID]) {
        let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        try #require(calls.count == 1, "Expected one call to \(name)")
        let call = calls[0]
        let expression = try #require(ast.arena.expr(call))
        let operands: (ExprID, [ExprID])? = if case let .memberCall(base, _, _, arguments, _) = expression {
            (base, arguments.map(\.expr))
        } else {
            nil
        }
        let (receiver, arguments) = try #require(operands)
        return (call, receiver, arguments)
    }

    func local(_ name: String) throws -> (symbol: SymbolID, initializer: ExprID) {
        let declaration = firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .localDecl(local, _, _, _, _, _, _) = expr else { return false }
            return ctx.interner.resolve(local) == name
        }
        let id = try #require(declaration, "Missing local \(name)")
        let expression = try #require(ast.arena.expr(id))
        let initializer: ExprID? = if case let .localDecl(_, _, _, value, _, _, _) = expression { value } else { nil }
        let symbol = try #require(sema.bindings.identifierSymbol(for: id))
        let value = try #require(initializer, "Missing initializer for \(name)")
        return (symbol, value)
    }

    func initializer(_ name: String) throws -> ExprID {
        try local(name).initializer
    }

    func checkCall(
        _ call: ExprID,
        to name: String,
        typeArguments: [TypeID],
        mapping: [Int: Int],
        result: TypeID,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> FunctionSignature {
        let binding = try #require(sema.bindings.callBinding(for: call), sourceLocation: sourceLocation)
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee), sourceLocation: sourceLocation)
        #expect(symbol.kind == .function, sourceLocation: sourceLocation)
        #expect(symbol.fqName == path(name), sourceLocation: sourceLocation)
        #expect(binding.substitutedTypeArguments == typeArguments, sourceLocation: sourceLocation)
        #expect(binding.parameterMapping == mapping, sourceLocation: sourceLocation)
        #expect(sema.bindings.exprType(for: call) == result, sourceLocation: sourceLocation)
        return try #require(sema.symbols.functionSignature(for: binding.chosenCallee), sourceLocation: sourceLocation)
    }
}
