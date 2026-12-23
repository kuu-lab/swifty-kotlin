@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct GenericCallConstraintSelectionTests {}

extension GenericCallConstraintSelectionTests {

    @Test func memberExtensionReceiverInfersOuterAndInnerTypeArguments() throws {
        let context = try semaContext(from: """
        interface Outcome<out V, out E>
        interface Scope<E> {
            fun <V> Outcome<V, E>.bind(): V
        }
        fun <V, E> binding(block: Scope<E>.() -> V): Outcome<V, E> = null as Outcome<V, E>
        fun parse(): Outcome<Int, String> = null as Outcome<Int, String>
        fun inferred() = binding { parse().bind() + 1 }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let inferred = try #require(sema.symbols.lookup(fqName: [context.interner.intern("inferred")]))
        let signature = try #require(sema.symbols.functionSignature(for: inferred))
        let outcome = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Outcome")]))
        let expected = sema.types.make(.classType(ClassType(
            classSymbol: outcome,
            args: [.invariant(sema.types.intType), .invariant(sema.types.stringType)]
        )))
        #expect(signature.returnType == expected)
    }
}

#if canImport(Testing)
extension GenericCallConstraintSelectionTests {

    @Test
    func memberFunctionTypeArgumentsSkipClassParametersAndLeaveUnderscoreOpen() throws {
        let fixture = ExplicitTypeArgumentFixture()
        let classParameter = fixture.typeParameter("C", "T")
        let firstFunctionParameter = fixture.typeParameter("C", "use", "R")
        let secondFunctionParameter = fixture.typeParameter("C", "use", "S")
        let candidate = fixture.define(.function, ["C", "use"])
        let classParameterType = fixture.typeParamType(classParameter)
        let firstType = fixture.typeParamType(firstFunctionParameter)
        let secondType = fixture.typeParamType(secondFunctionParameter)
        let parameterType = fixture.sema.types.make(.functionType(FunctionType(
            params: [classParameterType, firstType, secondType], returnType: firstType
        )))
        let signature = FunctionSignature(
            parameterTypes: [parameterType],
            returnType: fixture.sema.types.unitType,
            typeParameterSymbols: [classParameter, firstFunctionParameter, secondFunctionParameter],
            classTypeParameterCount: 1
        )

        let result = fixture.callChecker.applyExplicitTypeArgs(
            to: parameterType,
            signature: signature,
            candidate: candidate,
            explicitTypeArgs: [fixture.sema.types.stringType, .invalid, fixture.sema.types.intType],
            sema: fixture.sema
        )

        let expected = fixture.sema.types.make(.functionType(FunctionType(
            params: [classParameterType, fixture.sema.types.stringType, secondType],
            returnType: fixture.sema.types.stringType
        )))
        #expect(result == expected)
    }

    @Test
    func innerConstructorTypeArgumentsSkipCapturedEnclosingParameters() throws {
        let fixture = ExplicitTypeArgumentFixture()
        let outerParameter = fixture.typeParameter("Outer", "T")
        let firstInnerParameter = fixture.typeParameter("Outer", "Inner", "A")
        let secondInnerParameter = fixture.typeParameter("Outer", "Inner", "B")
        let outer = fixture.define(.class, ["Outer"])
        let inner = fixture.define(.class, ["Outer", "Inner"], flags: [.innerClass])
        fixture.sema.symbols.setParentSymbol(outer, for: inner)
        fixture.sema.types.setNominalTypeParameterSymbols([outerParameter], for: outer)
        fixture.sema.types.setNominalTypeParameterSymbols([firstInnerParameter, secondInnerParameter], for: inner)
        let constructor = fixture.define(.constructor, ["Outer", "Inner", "init"])
        fixture.sema.symbols.setParentSymbol(inner, for: constructor)
        let firstType = fixture.typeParamType(firstInnerParameter)
        let secondType = fixture.typeParamType(secondInnerParameter)
        let parameterType = fixture.sema.types.make(.functionType(FunctionType(
            params: [firstType, secondType], returnType: firstType
        )))
        let signature = FunctionSignature(
            parameterTypes: [parameterType],
            returnType: fixture.sema.types.unitType,
            typeParameterSymbols: [outerParameter, firstInnerParameter, secondInnerParameter],
            classTypeParameterCount: 3
        )

        let result = fixture.callChecker.applyExplicitTypeArgs(
            to: parameterType,
            signature: signature,
            candidate: constructor,
            explicitTypeArgs: [fixture.sema.types.stringType, .invalid, fixture.sema.types.intType],
            sema: fixture.sema
        )

        let expected = fixture.sema.types.make(.functionType(FunctionType(
            params: [fixture.sema.types.stringType, secondType],
            returnType: fixture.sema.types.stringType
        )))
        #expect(result == expected)
    }

    @Test
    func productionSemaTypesLambdasThroughConstructorAndMemberExplicitArguments() throws {
        let ctx = try semaContext(from: """
        class Box<A, B>(val block: (A) -> A, val other: B)
        class Carrier<C> {
            fun <R> use(block: (R) -> R): R = use(block)
        }
        fun sample(carrier: Carrier<String>) {
            val box = Box<Int, _>(ctor@{ constructorValue -> constructorValue }, 0)
            val member = carrier.use<Int>(member@{ memberValue -> memberValue })
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for label in ["ctor", "member"] {
            let functionType = try #require(lambdaFunctionType(label: label, ast: ast, sema: sema, interner: ctx.interner))
            #expect(functionType.params == [sema.types.intType], Comment(rawValue: label))
            #expect(functionType.returnType == sema.types.intType, Comment(rawValue: label))
        }
    }

    private func lambdaFunctionType(
        label: String,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> FunctionType? {
        let expectedLabel = interner.intern(label)
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .lambdaLiteral(_, _, lambdaLabel?, _) = expr,
                  lambdaLabel == expectedLabel,
                  let type = sema.bindings.exprType(for: exprID),
                  case let .functionType(functionType) = sema.types.kind(of: type)
            else { continue }
            return functionType
        }
        return nil
    }
}

private struct ExplicitTypeArgumentFixture {
    let interner = StringInterner()
    let sema: SemaModule
    let callChecker: CallTypeChecker

    init() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let bindings = BindingTable()
        let diagnostics = DiagnosticEngine()
        let sema = SemaModule(symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics)
        let ast = ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0)
        let driver = TypeCheckDriver(
            ast: ast,
            sema: sema,
            solver: ConstraintSolver(),
            resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(),
            interner: interner,
            diagnostics: diagnostics
        )
        self.sema = sema
        callChecker = CallTypeChecker(driver: driver)
    }

    func define(_ kind: SymbolKind, _ components: [String], flags: SymbolFlags = []) -> SymbolID {
        sema.symbols.define(
            kind: kind,
            name: interner.intern(components.last ?? ""),
            fqName: components.map { interner.intern($0) },
            declSite: nil,
            visibility: .public,
            flags: flags
        )
    }

    func typeParameter(_ components: String...) -> SymbolID {
        define(.typeParameter, components)
    }

    func typeParamType(_ symbol: SymbolID) -> TypeID {
        sema.types.make(.typeParam(TypeParamType(symbol: symbol)))
    }
}
#endif

#if canImport(Testing)
extension GenericCallConstraintSelectionTests {
    @Test
    func overloadRefinesNestedSelectorToTheExpectedElementType() throws {
        let context = try semaContext(from: """
        class KeySelector<T>(val select: (T) -> Int)
        fun <T> selectorBy(key: (T) -> Int): KeySelector<T> = KeySelector(key)
        fun pick(value: Int, key: KeySelector<in Int>): Int = value
        fun pick(value: Int): Int = 0
        fun pick(value: Int, limit: String): Int = 1
        fun main(): Int = pick(3, selectorBy { -it })
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let selector = try #require(nameRefCallExprID(named: "selectorBy", in: ast, interner: context.interner))
        let pick = try #require(nameRefCallExprID(named: "pick", in: ast, interner: context.interner))
        let chosen = try #require(sema.bindings.callBinding(for: pick)?.chosenCallee)
        let parameters = try #require(sema.symbols.functionSignature(for: chosen)?.parameterTypes)
        let result = try #require(sema.bindings.exprType(for: selector))
        #expect(sema.bindings.callBinding(for: selector)?.substitutedTypeArguments == [sema.types.intType])
        #expect(parameters.count == 2)
        let key = try #require(parameters.last)
        #expect(sema.types.isSubtype(result, key))
    }

}
#endif
