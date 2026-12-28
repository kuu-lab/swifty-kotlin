@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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

    @Test
    func bindingPlanKeepsProjectedOwnerSlotsAndStarHoles() {
        let types = TypeSystem()
        let owner = SymbolID(rawValue: 90)
        let parameters = (91...95).map { SymbolID(rawValue: Int32($0)) }
        let expanded = types.make(.classType(ClassType(
            classSymbol: owner,
            args: [.out(types.intType), .star, .in(types.stringType), .invariant(types.booleanType)]
        )))
        let original = FunctionSignature(
            parameterTypes: [], returnType: expanded,
            typeParameterSymbols: parameters, classTypeParameterCount: 4
        )
        let specialized = FunctionSignature(
            parameterTypes: [], returnType: expanded,
            typeParameterSymbols: [parameters[4]]
        )
        let args = OverloadResolver().typeAliasConstructorBindingArguments(
            TypeAliasConstructorContext(typeParameterSymbols: [], expandedType: expanded),
            original: original, specialized: specialized,
            substitution: [TypeVarID(rawValue: 0): types.longType], types: types
        )
        #expect(args == [
            TypeVarID(rawValue: 0): types.intType,
            TypeVarID(rawValue: 2): types.stringType,
            TypeVarID(rawValue: 3): types.booleanType,
            TypeVarID(rawValue: 4): types.longType,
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

        let box = define("Box", kind: .class, in: fixture)
        let args: [TypeArg] = [.invariant(secondType), .out(secondType), .in(secondType), .star]
        let enclosing: [TypeArg] = [.star, .in(secondType), .out(secondType), .invariant(secondType)]
        let nested = fixture.types.make(.classType(ClassType(
            classSymbol: box, args: args, enclosingTypeArgs: enclosing, nullability: .nullable
        )))
        let nullableInt = fixture.types.make(.primitive(.int, .nullable))
        let expected = fixture.types.make(.classType(ClassType(
            classSymbol: box, args: [.invariant(nullableInt), .out(nullableInt), .in(nullableInt), .star],
            enclosingTypeArgs: [.star, .in(nullableInt), .out(nullableInt), .invariant(nullableInt)],
            nullability: .nullable
        )))
        let phase = DataFlowSemaPhase()
        #expect(phase.expandNestedTypeAliases(
            in: nested, inProgress: [], depth: 0, symbols: fixture.symbols, types: fixture.types
        ) == expected)
        #expect(phase.expandNestedTypeAliases(
            in: expected, inProgress: [], depth: 0, symbols: fixture.symbols, types: fixture.types
        ) == expected)
        #expect(phase.expandNestedTypeAliases(
            in: nested, inProgress: [second], depth: 0, symbols: fixture.symbols, types: fixture.types
        ) == nested)
        #expect(phase.expandNestedTypeAliases(
            in: nested, inProgress: [], depth: TypeCheckHelpers.maxAliasExpansionDepth,
            symbols: fixture.symbols, types: fixture.types
        ) == nested)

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

    @Test
    func headerAliasSubstitutionKeepsInputAndProjectedArgumentShapes() {
        let fixture = makeHelpersFixture()
        let types = fixture.types
        let alias = define("Alias", kind: .typeAlias, in: fixture)
        let parameter = define("T", kind: .typeParameter, in: fixture)
        let box = define("Box", kind: .class, in: fixture)
        fixture.symbols.setTypeAliasTypeParameters([parameter], for: alias)
        let t = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let nullableT = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
        let projected = types.make(.classType(ClassType(
            classSymbol: box, args: [.invariant(nullableT), .out(t), .in(t)], enclosingTypeArgs: [.invariant(t)]
        )))
        let function = types.make(.functionType(FunctionType(
            contextReceivers: [t], receiver: t, params: [t, projected], returnType: t, isSuspend: true
        )))
        let phase = DataFlowSemaPhase()
        func substitute(_ argument: TypeArg) -> TypeID {
            phase.substituteTypeAliasParams(function, aliasSymbol: alias, typeArgs: [argument],
                                            symbols: fixture.symbols, types: types)
        }
        let starBox = types.make(.classType(ClassType(
            classSymbol: box, args: [.star, .star, .star], enclosingTypeArgs: [.star]
        )))
        let starFunction = types.make(.functionType(FunctionType(
            contextReceivers: [types.nothingType], receiver: types.nothingType,
            params: [types.nothingType, starBox], returnType: types.nullableAnyType, isSuspend: true
        )))
        #expect(substitute(.star) == starFunction)

        let nullableInt = types.makeNullable(types.intType)
        let outBox = types.make(.classType(ClassType(
            classSymbol: box, args: [.out(nullableInt), .out(types.intType), .in(types.intType)],
            enclosingTypeArgs: [.out(types.intType)]
        )))
        let outFunction = types.make(.functionType(FunctionType(
            contextReceivers: [types.intType], receiver: types.intType,
            params: [types.intType, outBox], returnType: types.intType, isSuspend: true
        )))
        #expect(substitute(.out(types.intType)) == outFunction)
    }

    @Test
    func headerKClassTypeKeepsDedicatedAndProjectedRepresentations() {
        let fixture = makeHelpersFixture()
        let types = fixture.types
        let path = ["kotlin", "reflect", "KClass"].map(fixture.interner.intern)
        let kClass = fixture.symbols.define(kind: .interface, name: path[path.count - 1], fqName: path,
                                            declSite: nil, visibility: .public)
        let parameter = define("T", kind: .typeParameter, in: fixture)
        types.kClassInterfaceSymbol = kClass
        types.setNominalTypeParameterSymbols([parameter], for: kClass)
        types.setNominalTypeParameterVariances([.invariant], for: kClass)
        let intRef = fixture.astArena.appendTypeRef(.named(
            path: [fixture.interner.intern("Int")], args: [], nullable: false
        ))
        let phase = DataFlowSemaPhase()
        func resolve(_ args: [TypeArgRef]) -> TypeID? {
            let ref = fixture.astArena.appendTypeRef(.named(path: path, args: args, nullable: true))
            return phase.resolveTypeRef(ref, ast: fixture.ast, symbols: fixture.symbols, types: types,
                                        interner: fixture.interner)
        }

        #expect(resolve([]) == types.makeKClassType(argument: types.anyType, nullability: .nullable))
        #expect(resolve([.invariant(intRef)]) == types.makeKClassType(argument: types.intType, nullability: .nullable))
        let projections: [(TypeArgRef, TypeArg)] = [
            (.star, .star), (.out(intRef), .out(types.intType)), (.in(intRef), .in(types.intType)),
        ]
        for (ref, argument) in projections {
            #expect(resolve([ref]) == types.make(.classType(ClassType(
                classSymbol: kClass, args: [argument], nullability: .nullable
            ))))
        }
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

@Suite
struct TypeAliasQualifierMemberAccessTests {
    private func context(_ sources: [String], includeStdlib: Bool = false) throws -> CompilationContext {
        let paths = sources.indices.map { "/typealias-qualifier/input\($0).kt" }
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: includeStdlib)
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        try runSema(ctx)
        return ctx
    }

    @Test func nestedClassConstructorThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { A2.Nested() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func bareNestedClassReferenceThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { val x = A2.Nested }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func innerClassConstructorThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer { inner class I }
        typealias A = Outer
        fun main() { A.I() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func nestedObjectThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { object Inner }
        typealias A2 = Outer2
        fun main() { A2.Inner }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func companionObjectThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { companion object { const val X = 1 } }
        typealias A2 = Outer2
        fun main() { val a = A2.Companion; val b = A2.Companion.X }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func namedCompanionThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer3 { companion object Named { fun go() = 1 } }
        typealias A3 = Outer3
        fun main() { A3.Named.go() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func chainedAliasQualifierIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        typealias B = A2
        fun main() { B.Nested() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func aliasQualifiedTypeReferenceIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { val x: A2.Nested? = null }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })
    }

    @Test func aliasQualifiedIsCheckIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { val x: Any = Outer2.Nested(); val b = x is A2.Nested }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })
    }

    @Test func companionFunctionThroughAliasResolves() throws {
        let ctx = try context(["""
        class Outer2 { companion object { fun make() = 1 } }
        typealias A2 = Outer2
        fun main() { A2.make() }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func companionPropertyThroughAliasResolves() throws {
        let ctx = try context(["""
        class Outer2 { companion object { const val X = 1 } }
        typealias A2 = Outer2
        fun main() { A2.X }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func enumEntryThroughAliasResolves() throws {
        let ctx = try context(["""
        enum class E { A, B }
        typealias EA = E
        fun main() { EA.A }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func directAliasConstructorResolves() throws {
        let ctx = try context(["""
        class Outer2(val x: Int = 1)
        typealias A2 = Outer2
        fun main() { A2() }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func aliasToNestedClassConstructorResolves() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias N = Outer2.Nested
        fun main() { N() }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func genuineClassNameNestedAccessStillResolves() throws {
        let ctx = try context(["""
        class Outer2 { class Nested; object Inner }
        fun main() { Outer2.Nested(); Outer2.Inner }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func importAliasQualifierStillResolvesNestedAccess() throws {
        let ctx = try context([
            """
            package other
            class Outer2 { class Nested }
            """,
            """
            import other.Outer2 as A2
            fun main() { A2.Nested() }
            """,
        ])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func instanceMemberThroughAliasStaysRejected() throws {
        let ctx = try context(["""
        class Outer2 { fun foo() = 1 }
        typealias A2 = Outer2
        fun main() { A2.foo() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}
