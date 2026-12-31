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
