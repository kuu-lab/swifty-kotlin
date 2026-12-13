#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ExplicitTypeArgumentAssignmentLeanMigrationTests {
    @Test
    func typedBridgePreservesOrderPlaceholdersPartialApplicationAndExcessHoles() throws {
        let memberTargets = try #require(LeanParser.explicitTypeArgumentAssignmentTargets(
            argumentValidities: [true, false, true],
            isConstructor: false,
            hasConstructorOwner: false,
            enclosingOwnerTypeParameterCount: 0,
            memberClassTypeParameterCount: 1,
            typeParameterCount: 4
        ))
        let expectedMemberTargets: [Int?] = [1, nil, 3]
        #expect(memberTargets == expectedMemberTargets)

        let constructorTargets = try #require(LeanParser.explicitTypeArgumentAssignmentTargets(
            argumentValidities: [true, false, true],
            isConstructor: true,
            hasConstructorOwner: true,
            enclosingOwnerTypeParameterCount: 2,
            memberClassTypeParameterCount: 0,
            typeParameterCount: 4
        ))
        let expectedConstructorTargets: [Int?] = [2, nil, nil]
        #expect(constructorTargets == expectedConstructorTargets)
    }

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
