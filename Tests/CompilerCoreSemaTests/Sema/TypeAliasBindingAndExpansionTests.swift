@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TypeAliasConstructorBindingTests {
    @Test(arguments: ["Mixed(1, \"text\", true, 2)", "Mixed<String, Int>(1, \"text\", true, 2)"])
    func kotlinCallBindsArgumentsInOriginalOrder(call: String) throws {
        let ctx = try semaContext(from: """
        class Quad<A, B, C, D>(val first: A, val second: B, val third: C, val fourth: D)
        typealias Mixed<X, Y> = Quad<Y, X, Boolean, Y>
        fun make() = \(call)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let quad = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Quad")]))
        let binding = try #require(sema.bindings.callBindings.values.first {
            sema.symbols.symbol($0.chosenCallee)?.kind == .constructor
                && sema.symbols.parentSymbol(for: $0.chosenCallee) == quad
        })
        #expect(binding.substitutedTypeArguments == [
            sema.types.intType, sema.types.stringType, sema.types.booleanType, sema.types.intType,
        ])
    }

    @Test(arguments: [false, true])
    func resolutionForwardsConstructorLocalArgument(starProjected: Bool) {
        let (ctx, symbols, types, interner) = makeSemaModule()
        func declare(_ name: String, kind: SymbolKind) -> SymbolID {
            let interned = interner.intern(name)
            return symbols.define(kind: kind, name: interned, fqName: [interned],
                                  declSite: nil, visibility: .public, flags: [])
        }
        let owner = declare("Quad", kind: .class)
        let constructor = declare("<init>", kind: .constructor)
        let parameters = ["A", "B", "C", "D", "Local", "X", "Y"].map { declare($0, kind: .typeParameter) }
        let parameterTypes = parameters.map { types.make(.typeParam(TypeParamType(symbol: $0))) }
        let ownerType = types.make(.classType(ClassType(
            classSymbol: owner, args: parameterTypes.prefix(4).map(TypeArg.invariant)
        )))
        let expandedType = types.make(.classType(ClassType(classSymbol: owner, args: [
            .invariant(parameterTypes[6]), .invariant(parameterTypes[5]),
            .invariant(types.longType), starProjected ? .star : .invariant(parameterTypes[6]),
        ])))
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: Array(parameterTypes.prefix(5)),
            returnType: ownerType,
            typeParameterSymbols: Array(parameters.prefix(5)),
            classTypeParameterCount: 4
        ), for: constructor)

        let call = CallExpr(
            range: makeRange(start: 0, end: 8), calleeName: interner.intern("Mixed"),
            args: [types.intType, types.stringType, types.longType, types.intType, types.booleanType]
                .map { CallArg(type: $0) },
            explicitTypeArgs: [types.stringType, types.intType],
            typeAliasConstructor: TypeAliasConstructorContext(
                typeParameterSymbols: Array(parameters.suffix(2)), expandedType: expandedType
            )
        )
        let result = OverloadResolver().resolveCall(candidates: [constructor], call: call, expectedType: nil, ctx: ctx)
        if starProjected {
            #expect(result.chosenCallee == nil)
            #expect(result.diagnostic?.code == "KSWIFTK-SEMA-0002")
            #expect(result.substitutedTypeArguments.isEmpty)
        } else {
            #expect(result.chosenCallee == constructor)
            #expect(result.diagnostic == nil)
            #expect(result.substitutedTypeArguments == [
                TypeVarID(rawValue: 0): types.intType, TypeVarID(rawValue: 1): types.stringType,
                TypeVarID(rawValue: 2): types.longType, TypeVarID(rawValue: 3): types.intType,
                TypeVarID(rawValue: 4): types.booleanType,
            ])
        }
    }
}

@Suite
struct TypeAliasExpansionLeanTests {
    @Test
    func expandsNullableExpectedTypeThroughAnActualAlias() throws {
        let ctx = try semaContext(from: [
            """
            expect class Platform
            typealias MaybePlatform = Platform?
            """,
            """
            class Implementation
            actual typealias Platform = Implementation
            fun readsNullable(value: MaybePlatform): Implementation? = value
            fun suppliesNull(): MaybePlatform = null
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let alias = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("MaybePlatform")]))
        let implementation = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Implementation")]))
        let expected = sema.types.make(.classType(ClassType(
            classSymbol: implementation, args: [], nullability: .nullable
        )))
        #expect(TypeCheckHelpers().expandTypeAlias(
            alias, typeArgs: [], sema: sema, visited: [], depth: 0
        ) == expected)
    }

    @Test(arguments: [true, false])
    func preservesTypeArgumentsAndNullabilityAcrossExpectActualLinks(actualIsAlias: Bool) {
        let fixture = makeHelpersFixture()
        let alias = define("Alias", kind: .typeAlias, in: fixture)
        let expected = define("Expected", kind: .class, flags: .expectDeclaration, in: fixture)
        let actualClass = define("Implementation", kind: .class, flags: .actualDeclaration, in: fixture)
        let actualAlias = define("ImplementationAlias", kind: .typeAlias, flags: .actualDeclaration, in: fixture)
        let parameter = define("T", kind: .typeParameter, in: fixture)
        let parameterType = fixture.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let args: [TypeArg] = [.invariant(fixture.types.intType)]
        let declared = fixture.types.make(.classType(ClassType(
            classSymbol: expected, args: args, nullability: .nullable
        )))
        fixture.symbols.setTypeAliasUnderlyingType(declared, for: alias)
        fixture.symbols.setTypeAliasTypeParameters([parameter], for: actualAlias)

        let helpers = TypeCheckHelpers()
        #expect(helpers.expandTypeAlias(alias, typeArgs: [], sema: fixture.sema, visited: [], depth: 0) == declared)
        fixture.symbols.setExpectActualLink(expect: expected, actual: actualIsAlias ? actualAlias : actualClass)
        if actualIsAlias {
            #expect(helpers.expandTypeAlias(alias, typeArgs: [], sema: fixture.sema, visited: [], depth: 0) == declared)
            fixture.symbols.setTypeAliasUnderlyingType(fixture.types.make(.classType(ClassType(
                classSymbol: actualClass, args: [.invariant(parameterType)], nullability: .nonNull
            ))), for: actualAlias)
        }

        let result = fixture.types.make(.classType(ClassType(
            classSymbol: actualClass, args: args, nullability: .nullable
        )))
        #expect(helpers.expandTypeAlias(alias, typeArgs: [], sema: fixture.sema, visited: [], depth: 0) == result)
    }

    @Test
    func keepsDepthAndCycleDiagnosticsAtTheAliasDeclaration() {
        let fixture = makeHelpersFixture()
        let firstRange = makeRange(start: 0, end: 1)
        let secondRange = makeRange(start: 2, end: 3)
        let first = define("First", kind: .typeAlias, range: firstRange, in: fixture)
        let second = define("Second", kind: .typeAlias, range: secondRange, in: fixture)
        let secondType = fixture.types.make(.classType(ClassType(classSymbol: second, args: [], nullability: .nullable)))
        fixture.symbols.setTypeAliasUnderlyingType(secondType, for: first)
        fixture.symbols.setTypeAliasUnderlyingType(fixture.types.intType, for: second)
        let helpers = TypeCheckHelpers()

        #expect(helpers.expandTypeAlias(
            first, typeArgs: [], sema: fixture.sema, visited: [], depth: 30, diagnostics: fixture.diagnostics
        ) == fixture.types.make(.primitive(.int, .nullable)))
        #expect(helpers.expandTypeAlias(
            first, typeArgs: [], sema: fixture.sema, visited: [], depth: 31, diagnostics: fixture.diagnostics
        ) == nil)
        #expect(fixture.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-ALIAS-DEPTH" }
            .compactMap(\.primaryRange) == [secondRange])

        let firstType = fixture.types.make(.classType(ClassType(classSymbol: first, args: [], nullability: .nonNull)))
        fixture.symbols.setTypeAliasUnderlyingType(firstType, for: second)
        DataFlowSemaPhase().validateTypeAliasCycles(
            symbols: fixture.symbols, types: fixture.types, diagnostics: fixture.diagnostics
        )

        #expect(helpers.expandTypeAlias(
            first, typeArgs: [], sema: fixture.sema, visited: [], depth: 0, diagnostics: fixture.diagnostics
        ) == nil)
        #expect(helpers.expandTypeAlias(
            first, typeArgs: [], sema: fixture.sema, visited: [first], depth: 32, diagnostics: fixture.diagnostics
        ) == nil)
        let diagnostics = fixture.diagnostics.diagnostics
        #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ALIAS-CYCLE" }
            .compactMap(\.primaryRange) == [firstRange, secondRange])
        #expect(diagnostics.count == 3)
    }

    private func define(
        _ name: String, kind: SymbolKind, flags: SymbolFlags = [],
        range: SourceRange? = nil, in fixture: HelpersFixture
    ) -> SymbolID {
        let name = fixture.interner.intern(name)
        return fixture.symbols.define(kind: kind, name: name, fqName: [name],
                                      declSite: range, visibility: .public, flags: flags)
    }
}
