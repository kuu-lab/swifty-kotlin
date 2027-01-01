@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension TypeCheckHelpersCoverageTests {
    @Test
    func testStaticPropertyLookupUsesOnlyMatchingEnclosingAncestors() {
        let fixture = makeTypeCheckFixture()
        let helpers = TypeCheckHelpers()
        let outerName = fixture.interner.intern("Outer")
        let innerName = fixture.interner.intern("Inner")
        let otherName = fixture.interner.intern("Other")
        let name = fixture.interner.intern("value")
        let outer = fixture.symbols.define(kind: .class, name: outerName, fqName: [outerName], declSite: nil, visibility: .public)
        let inner = fixture.symbols.define(kind: .class, name: innerName, fqName: [outerName, innerName], declSite: nil, visibility: .public)
        let other = fixture.symbols.define(kind: .class, name: otherName, fqName: [otherName], declSite: nil, visibility: .public)
        fixture.symbols.setParentSymbol(outer, for: inner)
        let outerProperty = fixture.symbols.define(kind: .property, name: name, fqName: [outerName, name], declSite: nil, visibility: .public, flags: [.static])
        let innerProperty = fixture.symbols.define(kind: .property, name: name, fqName: [outerName, innerName, name], declSite: nil, visibility: .public, flags: [.static])
        fixture.symbols.setParentSymbol(outer, for: outerProperty)
        fixture.symbols.setParentSymbol(inner, for: innerProperty)
        fixture.symbols.setPropertyType(fixture.types.intType, for: outerProperty)
        fixture.symbols.setPropertyType(fixture.types.stringType, for: innerProperty)
        func type(_ owner: SymbolID) -> TypeID {
            fixture.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        }
        var ctx = fixture.makeInferenceContext()
        ctx.enclosingClassSymbol = inner
        let onOuter = helpers.lookupStaticPropertyInClassScope(named: name, receiverType: type(outer), ctx: ctx)
        let onInner = helpers.lookupStaticPropertyInClassScope(named: name, receiverType: type(inner), ctx: ctx)
        #expect(onOuter?.symbol == outerProperty)
        #expect(onOuter?.type == fixture.types.intType)
        #expect(onInner?.symbol == innerProperty)
        #expect(onInner?.type == fixture.types.stringType)
        #expect(helpers.lookupStaticPropertyInClassScope(named: name, receiverType: type(other), ctx: ctx) == nil)
        #expect(helpers.lookupStaticPropertyInClassScope(named: fixture.interner.intern("missing"), receiverType: type(outer), ctx: ctx) == nil)
        ctx.enclosingClassSymbol = nil
        #expect(helpers.lookupStaticPropertyInClassScope(named: name, receiverType: type(outer), ctx: ctx) == nil)
    }

    @Test
    func testTypeAliasExpansionAndSubstitutionPaths() {
        let fixture = makeHelpersFixture()
        let helpers = TypeCheckHelpers()

        let tParam = fixture.symbols.define(
            kind: .typeParameter,
            name: fixture.interner.intern("T"),
            fqName: [fixture.interner.intern("Alias"), fixture.interner.intern("T")],
            declSite: nil,
            visibility: .private
        )
        let aliasSymbol = fixture.symbols.define(
            kind: .typeAlias,
            name: fixture.interner.intern("Alias"),
            fqName: [fixture.interner.intern("pkg"), fixture.interner.intern("Alias")],
            declSite: nil,
            visibility: .public
        )
        let typeParamType = fixture.types.make(.typeParam(TypeParamType(symbol: tParam, nullability: .nonNull)))
        fixture.symbols.setTypeAliasUnderlyingType(typeParamType, for: aliasSymbol)
        fixture.symbols.setTypeAliasTypeParameters([tParam], for: aliasSymbol)

        let expanded = helpers.expandTypeAlias(
            aliasSymbol,
            typeArgs: [.invariant(fixture.types.intType)],
            sema: fixture.sema,
            visited: [],
            depth: 0,
            diagnostics: fixture.diagnostics
        )
        #expect(expanded == fixture.types.intType)

        let aliasRef = fixture.astArena.appendTypeRef(
            .named(
                path: [fixture.interner.intern("Alias")],
                args: [.invariant(fixture.astArena.appendTypeRef(.named(path: [fixture.interner.intern("Int")], args: [], nullable: false)))],
                nullable: false
            )
        )
        let resolvedAlias = helpers.resolveTypeRef(
            aliasRef,
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner,
            diagnostics: fixture.diagnostics
        )
        #expect(resolvedAlias == fixture.types.intType)

        let aliasA = fixture.symbols.define(
            kind: .typeAlias,
            name: fixture.interner.intern("A"),
            fqName: [fixture.interner.intern("A")],
            declSite: nil,
            visibility: .public
        )
        let aliasB = fixture.symbols.define(
            kind: .typeAlias,
            name: fixture.interner.intern("B"),
            fqName: [fixture.interner.intern("B")],
            declSite: nil,
            visibility: .public
        )
        fixture.symbols.setTypeAliasUnderlyingType(
            fixture.types.make(.classType(ClassType(classSymbol: aliasB, args: [], nullability: .nonNull))),
            for: aliasA
        )
        fixture.symbols.setTypeAliasUnderlyingType(
            fixture.types.make(.classType(ClassType(classSymbol: aliasA, args: [], nullability: .nonNull))),
            for: aliasB
        )

        let cyclic = helpers.expandTypeAlias(
            aliasA,
            typeArgs: [],
            sema: fixture.sema,
            visited: [],
            depth: 0,
            diagnostics: fixture.diagnostics
        )
        #expect(cyclic == nil)
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ALIAS-CYCLE" })

        let overDepth = helpers.expandTypeAlias(
            aliasA,
            typeArgs: [],
            sema: fixture.sema,
            visited: [],
            depth: 32,
            diagnostics: fixture.diagnostics
        )
        #expect(overDepth == nil)
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ALIAS-DEPTH" })

        _ = helpers.expandTypeAlias(
            aliasSymbol,
            typeArgs: [],
            sema: fixture.sema,
            visited: [],
            depth: 0,
            diagnostics: fixture.diagnostics
        )
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0062" })

        let substituted = helpers.applyAliasSubstitution(
            typeParamType,
            argSubstitution: [tParam: .invariant(fixture.types.stringType)],
            sema: fixture.sema
        )
        #expect(substituted == fixture.types.stringType)
    }

    @Test
    func testSubstituteAliasArgAndNullabilityHelpers() {
        let fixture = makeHelpersFixture()
        let helpers = TypeCheckHelpers()
        let range = makeRange()

        let tp = fixture.symbols.define(
            kind: .typeParameter,
            name: fixture.interner.intern("U"),
            fqName: [fixture.interner.intern("U")],
            declSite: nil,
            visibility: .private
        )
        let tpType = fixture.types.make(.typeParam(TypeParamType(symbol: tp, nullability: .nullable)))

        let substitutedInvariant = helpers.substituteAliasArg(
            .invariant(tpType),
            argSubstitution: [tp: .invariant(fixture.types.intType)],
            sema: fixture.sema
        )
        if case let .invariant(inner) = substitutedInvariant {
            #expect(fixture.types.kind(of: inner) == .primitive(.int, .nullable))
        } else {
            Issue.record("Expected invariant")
        }

        let substitutedOut = helpers.substituteAliasArg(
            .out(tpType),
            argSubstitution: [tp: .star],
            sema: fixture.sema
        )
        #expect(substitutedOut == .star)

        let substitutedIn = helpers.substituteAliasArg(
            .in(tpType),
            argSubstitution: [tp: .in(fixture.types.stringType)],
            sema: fixture.sema
        )
        if case let .in(inner) = substitutedIn {
            #expect(fixture.types.kind(of: inner) == .stringStruct(.nullable))
        } else {
            Issue.record("Expected in")
        }

        #expect(
            helpers.applyNullabilityForTypeCheck(fixture.types.intType, types: fixture.types) ==
            fixture.types.make(.primitive(.int, .nullable))
        )
        #expect(
            helpers.applyNullabilityForTypeCheck(fixture.types.errorType, types: fixture.types) ==
            fixture.types.nullableAnyType
        )
        let nullableKClass = helpers.applyNullabilityForTypeCheck(
            fixture.types.makeKClassType(argument: fixture.types.intType),
            types: fixture.types
        )
        #expect(
            nullableKClass ==
            fixture.types.makeKClassType(argument: fixture.types.intType, nullability: .nullable)
        )

        let nonNullableParameter = fixture.types.make(.typeParam(TypeParamType(symbol: tp)))
        let nullableInt = fixture.types.make(.primitive(.int, .nullable))
        for (parameter, resultType) in [(tpType, nullableInt), (nonNullableParameter, fixture.types.intType)] {
            let replacements: [(TypeArg, TypeArg)] = [
                (.invariant(fixture.types.intType), .invariant(resultType)),
                (.out(fixture.types.intType), .out(resultType)),
                (.in(fixture.types.intType), .in(resultType)),
                (.star, .star),
            ]
            for (replacement, expectedInvariant) in replacements {
                let substitution = [tp: replacement]
                #expect(helpers.substituteAliasArg(.invariant(parameter), argSubstitution: substitution, sema: fixture.sema) == expectedInvariant)
                let expectedOut: TypeArg = replacement == .star ? .star : .out(resultType)
                let expectedIn: TypeArg = replacement == .star ? .star : .in(resultType)
                #expect(helpers.substituteAliasArg(.out(parameter), argSubstitution: substitution, sema: fixture.sema) == expectedOut)
                #expect(helpers.substituteAliasArg(.in(parameter), argSubstitution: substitution, sema: fixture.sema) == expectedIn)
                #expect(helpers.substituteAliasArg(.star, argSubstitution: substitution, sema: fixture.sema) == .star)
            }
        }

        #expect(helpers.typeArgInnerTypeForCheck(.star) == TypeID.invalid)
        #expect(helpers.typeArgInnerTypeForCheck(.out(fixture.types.intType)) == fixture.types.intType)

        let explicitTypeArgRef = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("Int")], args: [], nullable: false)
        )
        #expect(
            helpers.resolveExplicitTypeArgs([], ast: fixture.ast, sema: fixture.sema, interner: fixture.interner) ==
            []
        )
        #expect(
            helpers.resolveExplicitTypeArgs([explicitTypeArgRef], ast: fixture.ast, sema: fixture.sema, interner: fixture.interner) ==
            [fixture.types.intType]
        )

        #expect(helpers.isTerminatingExpr(.returnExpr(value: nil, range: range)))
        #expect(helpers.isTerminatingExpr(.throwExpr(value: fixture.astArena.appendExpr(.intLiteral(1, range)), range: range)))
        #expect(!(helpers.isTerminatingExpr(.intLiteral(1, range))))

        #expect(helpers.compoundAssignToBinaryOp(.plusAssign) == .add)
        #expect(helpers.compoundAssignToBinaryOp(.modAssign) == .modulo)
    }

    @Test
    func testMemberCallableSelection() {
        let fixture = makeHelpersFixture()
        let helpers = TypeCheckHelpers()

        let base = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Base"),
            fqName: [fixture.interner.intern("Base")],
            declSite: nil,
            visibility: .public
        )
        let child = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Child"),
            fqName: [fixture.interner.intern("Child")],
            declSite: nil,
            visibility: .public
        )
        fixture.symbols.setDirectSupertypes([base], for: child)

        let owner = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Owner"),
            fqName: [fixture.interner.intern("Owner")],
            declSite: nil,
            visibility: .public
        )
        let receiverType = fixture.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))

        let memberFn = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("m"),
            fqName: [fixture.interner.intern("Owner"), fixture.interner.intern("m")],
            declSite: nil,
            visibility: .public
        )
        fixture.symbols.setParentSymbol(owner, for: memberFn)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: receiverType, parameterTypes: [], returnType: fixture.types.unitType),
            for: memberFn
        )

        let candidates = helpers.collectMemberFunctionCandidates(
            named: fixture.interner.intern("m"),
            receiverType: receiverType,
            sema: fixture.sema,
            interner: fixture.interner
        )
        #expect(candidates == [memberFn])

        let propertySymbol = fixture.symbols.define(
            kind: .property,
            name: fixture.interner.intern("p"),
            fqName: [fixture.interner.intern("Owner"), fixture.interner.intern("p")],
            declSite: nil,
            visibility: .public
        )
        fixture.symbols.setPropertyType(fixture.types.intType, for: propertySymbol)
        #expect(helpers.lookupMemberProperty(named: fixture.interner.intern("p"), receiverType: receiverType, sema: fixture.sema) == nil)
        fixture.symbols.setParentSymbol(owner, for: propertySymbol)

        let propertyLookup = helpers.lookupMemberProperty(
            named: fixture.interner.intern("p"),
            receiverType: receiverType,
            sema: fixture.sema
        )
        let propertyLookupSymbol = propertyLookup?.symbol
        #expect(propertyLookupSymbol == propertySymbol)

        #expect(helpers.isNominalSubtype(child, of: base, symbols: fixture.symbols))
        #expect(!(helpers.isNominalSubtype(base, of: child, symbols: fixture.symbols)))

        let calleeExpr = ExprID(rawValue: 700)
        fixture.bindings.bindCallableTarget(calleeExpr, target: .symbol(memberFn))
        #expect(helpers.callableTargetForCalleeExpr(calleeExpr, sema: fixture.sema) == .symbol(memberFn))

        let calleeExpr2 = ExprID(rawValue: 701)
        fixture.bindings.bindIdentifier(calleeExpr2, symbol: propertySymbol)
        #expect(helpers.callableTargetForCalleeExpr(calleeExpr2, sema: fixture.sema) == .localValue(propertySymbol))

        let callableType = helpers.callableFunctionType(
            for: FunctionSignature(receiverType: receiverType, parameterTypes: [fixture.types.intType], returnType: fixture.types.unitType),
            bindReceiver: false,
            sema: fixture.sema
        )
        if case let .functionType(ft) = fixture.types.kind(of: callableType) {
            #expect(ft.params.count == 2)
        } else {
            Issue.record("Expected function type")
        }

        let chooserA = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("choose"),
            fqName: [fixture.interner.intern("chooseA")],
            declSite: nil,
            visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [fixture.types.anyType], returnType: fixture.types.anyType),
            for: chooserA
        )
        let chooserB = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("choose"),
            fqName: [fixture.interner.intern("chooseB")],
            declSite: nil,
            visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [fixture.types.intType], returnType: fixture.types.intType),
            for: chooserB
        )

        let expectedFnType = fixture.types.make(
            .functionType(FunctionType(params: [fixture.types.intType], returnType: fixture.types.intType, isSuspend: false, nullability: .nonNull))
        )
        let chosen = helpers.chooseCallableReferenceTarget(
            from: [chooserA, chooserB],
            expectedType: expectedFnType,
            bindReceiver: true,
            sema: fixture.sema
        )
        #expect(chosen == chooserB)

        let defaultChosen = helpers.chooseCallableReferenceTarget(
            from: [chooserB, chooserA],
            expectedType: fixture.types.intType,
            bindReceiver: true,
            sema: fixture.sema
        )
        #expect(defaultChosen == nil)
        #expect(helpers.chooseCallableReferenceTarget(
            from: [chooserA], expectedType: fixture.types.intType, bindReceiver: true, sema: fixture.sema
        ) == chooserA)
    }
}

extension TypeCheckHelpersCoverageTests {
    @Test
    func testEmitVisibilityErrorAndBindErrorType() throws {
        let fixture = makeHelpersFixture()
        let helpers = TypeCheckHelpers()

        let privateSymbolID = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("privateFn"),
            fqName: [fixture.interner.intern("privateFn")],
            declSite: makeRange(),
            visibility: .private
        )
        let protectedSymbolID = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("protectedFn"),
            fqName: [fixture.interner.intern("protectedFn")],
            declSite: makeRange(),
            visibility: .protected
        )

        let privateSymbol = fixture.symbols.symbol(privateSymbolID)
        let protectedSymbol = fixture.symbols.symbol(protectedSymbolID)

        helpers.emitVisibilityError(
            for: try #require(privateSymbol),
            name: "privateFn",
            range: makeRange(),
            diagnostics: fixture.diagnostics
        )
        helpers.emitVisibilityError(
            for: try #require(protectedSymbol),
            name: "protectedFn",
            range: makeRange(),
            diagnostics: fixture.diagnostics
        )

        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" })
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0041" })

        let exprID = ExprID(rawValue: 123)
        let result = helpers.bindAndReturnErrorType(exprID, sema: fixture.sema)
        #expect(result == fixture.types.errorType)
        #expect(fixture.bindings.exprType(for: exprID) == fixture.types.errorType)
    }

    @Test
    func testStableLocalSymbolIterableAndBuiltinReturnTypes() {
        let fixture = makeHelpersFixture()
        let helpers = TypeCheckHelpers()

        let stableLocal = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("stable"),
            fqName: [fixture.interner.intern("stable")],
            declSite: nil,
            visibility: .private
        )
        let mutableLocal = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("mutable"),
            fqName: [fixture.interner.intern("mutable")],
            declSite: nil,
            visibility: .private,
            flags: [.mutable]
        )
        let fnSymbol = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("f"),
            fqName: [fixture.interner.intern("f")],
            declSite: nil,
            visibility: .public
        )

        #expect(helpers.isStableLocalSymbol(stableLocal, sema: fixture.sema))
        #expect(!(helpers.isStableLocalSymbol(mutableLocal, sema: fixture.sema)))
        #expect(!(helpers.isStableLocalSymbol(fnSymbol, sema: fixture.sema)))
        #expect(!(helpers.isStableLocalSymbol(SymbolID(rawValue: 999), sema: fixture.sema)))

        let intArraySymbol = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("IntArray"),
            fqName: [fixture.interner.intern("kotlin"), fixture.interner.intern("IntArray")],
            declSite: nil,
            visibility: .public
        )
        let intArrayType = fixture.types.make(
            .classType(ClassType(classSymbol: intArraySymbol, args: [], nullability: .nonNull))
        )

        #expect(
            helpers.arrayElementType(for: intArrayType, sema: fixture.sema, interner: fixture.interner) ==
            fixture.types.intType
        )
        #expect(
            helpers.arrayElementType(for: fixture.types.intType, sema: fixture.sema, interner: fixture.interner) == nil
        )

        #expect(
            helpers.iterableElementType(for: fixture.types.intType, isRangeExpr: true, sema: fixture.sema, interner: fixture.interner) ==
            fixture.types.intType
        )
        #expect(
            helpers.iterableElementType(for: intArrayType, isRangeExpr: false, sema: fixture.sema, interner: fixture.interner) ==
            fixture.types.intType
        )
        let userIntArray = fixture.symbols.define(
            kind: .class, name: fixture.interner.intern("IntArray"),
            fqName: [fixture.interner.intern("IntArray")], declSite: nil, visibility: .public
        )
        let userIntArrayType = fixture.types.make(.classType(ClassType(classSymbol: userIntArray, args: [], nullability: .nonNull)))
        #expect(helpers.iterableElementType(for: userIntArrayType, isRangeExpr: false, sema: fixture.sema, interner: fixture.interner) == nil)

        #expect(
            helpers.kxMiniCoroutineBuiltinReturnType(
                calleeName: fixture.interner.intern("runBlocking"),
                argumentCount: 1,
                hasImplicitReceiver: false,
                sema: fixture.sema,
                interner: fixture.interner
            ) ==
            fixture.types.anyType
        )
        #expect(
            helpers.kxMiniCoroutineBuiltinReturnType(
                calleeName: fixture.interner.intern("launch"),
                argumentCount: 1,
                hasImplicitReceiver: false,
                sema: fixture.sema,
                interner: fixture.interner
            ) ==
            fixture.types.anyType
        )
        // Expect/actual declarations can coexist at one qualified name.
        // The synthetic fallback must keep selecting the smallest ID.
        let jobName = fixture.interner.intern("Job")
        let jobPath = ["kotlinx", "coroutines", "Job"].map(fixture.interner.intern)
        let expectedJob = fixture.symbols.define(
            kind: .interface, name: jobName, fqName: jobPath,
            declSite: nil, visibility: .public, flags: [.expectDeclaration]
        )
        let actualJob = fixture.symbols.define(
            kind: .interface, name: jobName, fqName: jobPath,
            declSite: nil, visibility: .public, flags: [.actualDeclaration]
        )
        #expect(expectedJob.rawValue < actualJob.rawValue)
        #expect(Set(fixture.symbols.lookupAll(fqName: jobPath)) == [expectedJob, actualJob])
        let launchType = helpers.kxMiniCoroutineBuiltinReturnType(
            calleeName: fixture.interner.intern("launch"), argumentCount: 1,
            hasImplicitReceiver: false,
            sema: fixture.sema, interner: fixture.interner
        )
        #expect(launchType == fixture.types.make(.classType(ClassType(
            classSymbol: expectedJob, args: [], nullability: .nonNull
        ))))
        #expect(
            helpers.kxMiniCoroutineBuiltinReturnType(
                calleeName: fixture.interner.intern("kk_array_get"),
                argumentCount: 2,
                hasImplicitReceiver: false,
                sema: fixture.sema,
                interner: fixture.interner
            ) ==
            fixture.types.anyType
        )
        #expect(
            helpers.kxMiniCoroutineBuiltinReturnType(
                calleeName: fixture.interner.intern("__kk_list_get"),
                argumentCount: 2,
                hasImplicitReceiver: false,
                sema: fixture.sema,
                interner: fixture.interner
            ) ==
            fixture.types.anyType
        )
        for count in 0...2 {
            for hasReceiver in [false, true] {
                var receiverReads = 0
                func receiverAvailable() -> Bool {
                    receiverReads += 1
                    return hasReceiver
                }
                let actual = helpers.kxMiniCoroutineBuiltinReturnType(
                    calleeName: fixture.interner.intern("toList"),
                    argumentCount: count,
                    hasImplicitReceiver: receiverAvailable(),
                    sema: fixture.sema,
                    interner: fixture.interner
                )
                #expect(actual == (hasReceiver && count < 2 ? fixture.types.anyType : nil))
                #expect(receiverReads == (count < 2 ? 1 : 0))
            }
        }
        #expect(
            helpers.kxMiniCoroutineBuiltinReturnType(
                calleeName: fixture.interner.intern("unknown"),
                argumentCount: 1,
                hasImplicitReceiver: false,
                sema: fixture.sema,
                interner: fixture.interner
            ) == nil
        )
        #expect(
            helpers.kxMiniCoroutineBuiltinReturnType(
                calleeName: nil,
                argumentCount: 1,
                hasImplicitReceiver: false,
                sema: fixture.sema,
                interner: fixture.interner
            ) == nil
        )
    }

    @Test
    func testResolveBuiltinAndTypeRefVariants() {
        let fixture = makeHelpersFixture()
        let helpers = TypeCheckHelpers()

        #expect(
            helpers.resolveBuiltinTypeName(fixture.interner.intern("Int"), types: fixture.types, interner: fixture.interner) ==
            fixture.types.intType
        )
        #expect(
            helpers.resolveBuiltinTypeName(
                fixture.interner.intern("Any"),
                nullability: .nullable,
                types: fixture.types,
                interner: fixture.interner
            ) ==
            fixture.types.nullableAnyType
        )
        #expect(
            helpers.resolveBuiltinTypeName(
                fixture.interner.intern("Nothing"),
                nullability: .nullable,
                types: fixture.types,
                interner: fixture.interner
            ) ==
            fixture.types.nullableNothingType
        )
        #expect(helpers.resolveBuiltinTypeName(fixture.interner.intern("Unknown"), types: fixture.types, interner: fixture.interner) == nil)

        let intRef = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("Int")], args: [], nullable: false)
        )
        let nullableIntRef = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("Int")], args: [], nullable: true)
        )
        let fnRef = fixture.astArena.appendTypeRef(
            .functionType(contextReceivers: [nullableIntRef], receiver: intRef, params: [intRef, nullableIntRef], returnType: nullableIntRef, isSuspend: true, nullable: false)
        )
        let intersectionRef = fixture.astArena.appendTypeRef(.intersection(parts: [intRef, nullableIntRef]))

        #expect(
            helpers.resolveTypeRef(intRef, ast: fixture.ast, sema: fixture.sema, interner: fixture.interner) ==
            fixture.types.intType
        )

        let resolvedFn = helpers.resolveTypeRef(fnRef, ast: fixture.ast, sema: fixture.sema, interner: fixture.interner)
        if case let .functionType(ft) = fixture.types.kind(of: resolvedFn) {
            let nullableInt = fixture.types.make(.primitive(.int, .nullable))
            #expect(ft.contextReceivers == [nullableInt])
            #expect(ft.receiver == fixture.types.intType)
            #expect(ft.params == [fixture.types.intType, nullableInt])
            #expect(ft.returnType == nullableInt)
            #expect(ft.isSuspend)
        } else {
            Issue.record("Expected functionType")
        }

        let projections = helpers.resolveTypeArgRefsForTypeCheck(
            [.invariant(intRef), .out(nullableIntRef), .in(intRef), .star],
            ast: fixture.ast, sema: fixture.sema, interner: fixture.interner
        )
        #expect(projections == [
            .invariant(fixture.types.intType), .out(fixture.types.make(.primitive(.int, .nullable))),
            .in(fixture.types.intType), .star,
        ])

        let resolvedIntersection = helpers.resolveTypeRef(
            intersectionRef,
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner
        )
        if case let .intersection(parts) = fixture.types.kind(of: resolvedIntersection) {
            #expect(parts.count == 2)
        } else {
            Issue.record("Expected intersection")
        }

        let unresolvedRef = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("MissingType")], args: [], nullable: false)
        )
        let unresolved = helpers.resolveTypeRef(
            unresolvedRef,
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner,
            diagnostics: fixture.diagnostics
        )
        #expect(unresolved == fixture.types.errorType)
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })

        #expect(
            helpers.resolveTypeRef(TypeRefID(rawValue: 9999), ast: fixture.ast, sema: fixture.sema, interner: fixture.interner) ==
            fixture.types.errorType
        )
    }

    @Test
    func testResolveAnnotatedExtensionFunctionTypeVariants() {
        let fixture = makeHelpersFixture()
        let helpers = TypeCheckHelpers()
        let location = CompilerCore.SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let site = SourceRange(start: location, end: location)
        let markerName = fixture.interner.intern("ExtensionFunctionType")
        let marker = fixture.symbols.define(
            kind: .annotationClass, name: markerName, fqName: [fixture.interner.intern("kotlin"), markerName],
            declSite: nil, visibility: .public
        )
        fixture.symbols.markImportedStdlibSymbol(marker)

        let function2Name = fixture.interner.intern("Function2")
        _ = fixture.symbols.define(
            kind: .class,
            name: function2Name,
            fqName: [function2Name],
            declSite: nil,
            visibility: .public
        )
        let listName = fixture.interner.intern("List")
        _ = fixture.symbols.define(
            kind: .class,
            name: listName,
            fqName: [listName],
            declSite: nil,
            visibility: .public
        )

        let intRef = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("Int")], args: [], nullable: false)
        )
        let function2Ref = fixture.astArena.appendTypeRef(
            .named(
                path: [function2Name],
                args: [.invariant(intRef), .invariant(intRef), .invariant(intRef)],
                nullable: false
            )
        )
        let annotatedFunction2Ref = fixture.astArena.appendTypeRef(
            .annotated(base: function2Ref, annotations: [AnnotationNode(name: "ExtensionFunctionType")])
        )

        let resolved = helpers.resolveTypeRef(
            annotatedFunction2Ref,
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner,
            diagnostics: fixture.diagnostics,
            usageRange: site
        )

        if case let .functionType(ft) = fixture.types.kind(of: resolved) {
            #expect(ft.receiver == fixture.types.intType)
            #expect(ft.params == [fixture.types.intType])
            #expect(ft.returnType == fixture.types.intType)
            #expect(!(ft.isSuspend))
            #expect(ft.nullability == .nonNull)
        } else {
            Issue.record("Expected extension function type to normalize to functionType")
        }

        let listRef = fixture.astArena.appendTypeRef(
            .named(path: [listName], args: [.invariant(intRef)], nullable: false)
        )
        let annotatedListRef = fixture.astArena.appendTypeRef(
            .annotated(base: listRef, annotations: [AnnotationNode(name: "ExtensionFunctionType")])
        )
        let invalidResult = helpers.resolveTypeRef(
            annotatedListRef,
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner,
            diagnostics: fixture.diagnostics,
            usageRange: site
        )

        #expect(invalidResult == fixture.types.errorType)
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-EXTFN-TYPE" })
    }
}
