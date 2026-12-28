#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension OverloadResolverTests {
    @Test func contravariantFunctionInputsKeepTheCorrespondingRigidSymbols() throws {
        let (resolver, types, symbols, interner, _) = makeEnv()
        let parameter = defineSymbol(kind: .typeParameter, name: "T", suffix: "rigid_input_T",
                                     symbols: symbols, interner: interner)
        let t = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let variable = TypeVarID(rawValue: 0)
        let withT = types.make(.functionType(FunctionType(params: [t], returnType: types.unitType)))
        let withInt = types.make(.functionType(FunctionType(params: [types.intType], returnType: types.unitType)))
        let blame = makeRange(start: 0, end: 2)

        for rigid in [false, true] {
            let marked: Set<SymbolID> = rigid ? [parameter] : []
            let reverseRight = resolver.decomposeSubtypeConstraint(
                subtype: withT, supertype: withInt, typeVarBySymbol: [parameter: variable],
                typeSystem: types, blameRange: blame, rigidSubtypeTypeParameters: marked
            )
            let right = try #require(reverseRight.first)
            #expect(right.kind == .subtype)
            #expect(right.left == .type(types.intType))
            #expect(right.right == (rigid ? .type(t) : .variable(variable)))
            #expect(right.blameRange == blame)

            let reverseLeft = resolver.decomposeSubtypeConstraint(
                subtype: withInt, supertype: withT, typeVarBySymbol: [parameter: variable],
                typeSystem: types, blameRange: blame, rigidSupertypeTypeParameters: marked
            )
            let left = try #require(reverseLeft.first)
            #expect(left.kind == .subtype)
            #expect(left.left == (rigid ? .type(t) : .variable(variable)))
            #expect(left.right == .type(types.intType))
            #expect(left.blameRange == blame)
        }
    }

    @Test func testUnifiedInference_StarProjectionProducesNoConstraint() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "star_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let boxSym = defineSymbol(kind: .class, name: "Box", suffix: "star_Box", symbols: symbols, interner: interner)
        // Parameter: Box<*>  (star projection on supertype side)
        let boxOfT = types.make(.classType(ClassType(classSymbol: boxSym, args: [.star])))
        // Arg: Box<Int>
        let boxOfInt = types.make(.classType(ClassType(classSymbol: boxSym, args: [.invariant(intType)])))

        let fn = defineSymbol(kind: .function, name: "takeStar", suffix: "star_takeStar", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "b", suffix: "star_b", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [boxOfT],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6000, end: 6010),
            calleeName: interner.intern("takeStar"),
            args: [CallArg(type: boxOfInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        // Star projection means no constraint is generated for that type arg pair.
        // The simple type constraint Box<Int> <: Box<*> still fails because they are
        // structurally different, so candidate is rejected.
        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic != nil)
    }

    // MARK: - Coverage: incompatible variance triggers invariant fallback

    @Test func testUnifiedInference_IncompatibleVarianceFallsBackToInvariant() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "ivar_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let pairSym = defineSymbol(kind: .class, name: "Pair", suffix: "ivar_Pair", symbols: symbols, interner: interner)
        // Parameter type: Pair<T> — an invariant type argument. A projected
        // argument cannot decompose against it positionally, so the solver
        // falls back to treating both sides as invariant. (`.out` vs `.in`
        // has dedicated capture semantics and never reaches this fallback.)
        let pairOfT = types.make(.classType(ClassType(classSymbol: pairSym, args: [.invariant(tType)])))
        // Argument type: Pair<out Int> (covariant projection)
        let pairOfOutInt = types.make(.classType(ClassType(classSymbol: pairSym, args: [.out(intType)])))

        let fn = defineSymbol(kind: .function, name: "mixVar", suffix: "ivar_mixVar", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "p", suffix: "ivar_p", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [pairOfT],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6020, end: 6030),
            calleeName: interner.intern("mixVar"),
            args: [CallArg(type: pairOfOutInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        // Invariant fallback means T = Int (both directions)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    @Test func projectionDecompositionKeepsRigidSideAndConstraintOrder() {
        let (resolver, types, symbols, interner, _) = makeEnv()
        let t = defineSymbol(kind: .typeParameter, name: "T", suffix: "rigid_T", symbols: symbols, interner: interner)
        let u = defineSymbol(kind: .typeParameter, name: "U", suffix: "rigid_U", symbols: symbols, interner: interner)
        let box = defineSymbol(kind: .class, name: "Box", suffix: "rigid_Box", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: t)))
        let uType = types.make(.typeParam(TypeParamType(symbol: u)))
        let uVar = TypeVarID(rawValue: 1)
        let variables = [t: TypeVarID(rawValue: 0), u: uVar]
        let range = makeRange(start: 1, end: 2)
        func nominal(_ argument: TypeArg) -> TypeID {
            types.make(.classType(ClassType(classSymbol: box, args: [argument])))
        }
        let cases: [(TypeArg, TypeArg, [ConstraintOperand], [ConstraintOperand])] = [
            (.invariant(tType), .invariant(uType), [.type(tType), .variable(uVar)], [.variable(uVar), .type(tType)]),
            (.out(tType), .out(uType), [.type(tType)], [.variable(uVar)]),
            (.in(tType), .in(uType), [.variable(uVar)], [.type(tType)]),
            (.out(tType), .in(uType), [.variable(uVar)], [.type(types.nothingType)]),
            (.in(tType), .out(uType), [.type(types.nullableAnyType)], [.variable(uVar)]),
            (.out(tType), .invariant(uType), [.type(tType), .variable(uVar)], [.variable(uVar), .type(tType)]),
            (.star, .invariant(uType), [.type(types.nullableAnyType), .variable(uVar)], [.variable(uVar), .type(types.nullableAnyType)]),
        ]
        for (sub, sup, left, right) in cases {
            let constraints = resolver.decomposeSubtypeConstraint(
                subtype: nominal(sub), supertype: nominal(sup),
                typeVarBySymbol: variables, typeSystem: types, blameRange: range,
                rigidSubtypeTypeParameters: [t]
            )
            #expect(constraints.map(\.left) == left)
            #expect(constraints.map(\.right) == right)
            #expect(constraints.allSatisfy { $0.kind == .subtype && $0.blameRange == range })
        }
    }

    // MARK: - Coverage: nullability mismatch in class type falls through to simple constraint

    @Test func testUnifiedInference_NullabilityMismatchClassTypeFallsThrough() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "null_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listSym = defineSymbol(kind: .class, name: "List", suffix: "null_List", symbols: symbols, interner: interner)
        // Parameter: List<T>? (nullable) – allows nullable argument
        let listOfT = types.make(.classType(ClassType(classSymbol: listSym, args: [.invariant(tType)], nullability: .nullable)))
        // Argument: List<Int> (nonNull) – nullability differs but super is nullable so ok
        let listOfIntNonNull = types.make(.classType(ClassType(classSymbol: listSym, args: [.invariant(intType)], nullability: .nonNull)))

        let fn = defineSymbol(kind: .function, name: "takeList", suffix: "null_takeList", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "l", suffix: "null_l", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [listOfT],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6040, end: 6050),
            calleeName: interner.intern("takeList"),
            args: [CallArg(type: listOfIntNonNull)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        // Nullability differs but supertype is nullable, so decomposition proceeds.
        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // MARK: - Coverage: function type param count mismatch falls through

    @Test func testUnifiedInference_FunctionTypeParamCountMismatchFallsThrough() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "fpm_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        // Parameter type: (T, T) -> T  (2 params)
        let funcOfTT = types.make(.functionType(FunctionType(params: [tType, tType], returnType: tType)))
        // Argument type: (Int) -> Int  (1 param – mismatch)
        let funcOfInt = types.make(.functionType(FunctionType(params: [intType], returnType: intType)))

        let fn = defineSymbol(kind: .function, name: "applyFn", suffix: "fpm_applyFn", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "f", suffix: "fpm_f", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [funcOfTT],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6060, end: 6070),
            calleeName: interner.intern("applyFn"),
            args: [CallArg(type: funcOfInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        // Param count mismatch means function decomposition is skipped.
        // Falls through to simple type constraint which may fail.
        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic != nil)
    }

    // MARK: - Coverage: Case 4 backward inference with class type var on subtype side

    @Test func testUnifiedInference_SubtypeSideClassDecomposition() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "sub4_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let wrapSym = defineSymbol(kind: .class, name: "Wrap", suffix: "sub4_Wrap", symbols: symbols, interner: interner)
        // Return type: Wrap<T> – type variable on subtype side when matched against expected type
        let wrapOfT = types.make(.classType(ClassType(classSymbol: wrapSym, args: [.invariant(tType)])))
        let wrapOfInt = types.make(.classType(ClassType(classSymbol: wrapSym, args: [.invariant(intType)])))

        let fn = defineSymbol(kind: .function, name: "makeWrap", suffix: "sub4_makeWrap", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "x", suffix: "sub4_x", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType],
                returnType: wrapOfT,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6080, end: 6090),
            calleeName: interner.intern("makeWrap"),
            args: [CallArg(type: intType)]
        )
        // Expected type is Wrap<Int> – triggers Case 4 (subtype side class decomposition)
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: wrapOfInt, ctx: ctx)
        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)

        // The intersection walk must preserve its part order and forward the
        // original rigid-supertype set to each recursive decomposition.
        let range = makeRange(start: 6080, end: 6090)
        let variable = TypeVarID(rawValue: 0)
        let intersection = types.make(.intersection([tType, intType, tType]))
        let flexible = resolver.decomposeSubtypeConstraint(
            subtype: intType, supertype: intersection, typeVarBySymbol: [tSym: variable],
            typeSystem: types, blameRange: range
        )
        let rigid = resolver.decomposeSubtypeConstraint(
            subtype: intType, supertype: intersection, typeVarBySymbol: [tSym: variable],
            typeSystem: types, blameRange: range, rigidSupertypeTypeParameters: [tSym]
        )
        #expect(flexible.map(\.right) == [.variable(variable), .type(intType), .variable(variable)])
        #expect(rigid.map(\.right) == [.type(tType), .type(intType), .type(tType)])
        for row in flexible + rigid {
            #expect(row.left == .type(intType))
            #expect(row.kind == .subtype && row.blameRange == range)
        }
    }

    // MARK: - Coverage: isSuspend mismatch in function type falls through

    @Test(arguments: [false, true])
    func testUnifiedInference_SuspendFunctionTypeConversion(parameterIsSuspend: Bool) {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "susp_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let parameterFunction = types.make(.functionType(FunctionType(
            params: [tType], returnType: tType, isSuspend: parameterIsSuspend
        )))
        let argumentFunction = types.make(.functionType(FunctionType(
            params: [intType], returnType: intType, isSuspend: !parameterIsSuspend
        )))

        let fn = defineSymbol(kind: .function, name: "runSusp", suffix: "susp_runSusp", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "f", suffix: "susp_f", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [parameterFunction],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6100, end: 6110),
            calleeName: interner.intern("runSusp"),
            args: [CallArg(type: argumentFunction)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        // Kotlin permits lifting a non-suspend value to a suspend function type.
        if parameterIsSuspend {
            #expect(resolved.chosenCallee == fn)
            #expect(resolved.diagnostic == nil)
            #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
        } else {
            #expect(resolved.chosenCallee == nil)
            #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0473")
        }
    }

    // MARK: - Coverage: class type arg count mismatch falls through

    @Test func testUnifiedInference_ClassArgCountMismatchFallsThrough() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "acm_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let boxSym = defineSymbol(kind: .class, name: "Box", suffix: "acm_Box", symbols: symbols, interner: interner)
        // Parameter: Box<T> (1 type arg)
        let boxOfT = types.make(.classType(ClassType(classSymbol: boxSym, args: [.invariant(tType)])))
        // Argument: Box<Int, Int> (2 type args – mismatch)
        let boxOfIntInt = types.make(.classType(ClassType(classSymbol: boxSym, args: [.invariant(intType), .invariant(intType)])))

        let fn = defineSymbol(kind: .function, name: "takeBox", suffix: "acm_takeBox", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "b", suffix: "acm_b", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [boxOfT],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6120, end: 6130),
            calleeName: interner.intern("takeBox"),
            args: [CallArg(type: boxOfIntInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        // Arg count mismatch → decomposition falls through to simple type constraint
        // which fails because Box<Int,Int> is not subtype of Box<T>.
        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic != nil)
    }

    // MARK: - Coverage: different class symbols falls through

    @Test func testUnifiedInference_DifferentClassSymbolFallsThrough() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "dcs_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listSym = defineSymbol(kind: .class, name: "List", suffix: "dcs_List", symbols: symbols, interner: interner)
        let setSym = defineSymbol(kind: .class, name: "Set", suffix: "dcs_Set", symbols: symbols, interner: interner)
        // Parameter: List<T>
        let listOfT = types.make(.classType(ClassType(classSymbol: listSym, args: [.invariant(tType)])))
        // Argument: Set<Int> (different class symbol)
        let setOfInt = types.make(.classType(ClassType(classSymbol: setSym, args: [.invariant(intType)])))

        let fn = defineSymbol(kind: .function, name: "takeList", suffix: "dcs_takeList", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "l", suffix: "dcs_l", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [listOfT],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6140, end: 6150),
            calleeName: interner.intern("takeList"),
            args: [CallArg(type: setOfInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        // Different class symbols → decomposition falls through to simple constraint
        // which fails because Set<Int> is not subtype of List<T>.
        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic != nil)
    }

    // MARK: - Coverage: non-generic type on supertype side (no decomposition)

    @Test func testUnifiedInference_NonGenericSupertypeSkipsDecomposition() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "ng_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))

        // Parameter type is plain Int (no type vars, no generic class)
        let fn = defineSymbol(kind: .function, name: "plainParam", suffix: "ng_plainParam", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "x", suffix: "ng_x", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType],
                returnType: tType,
                valueParameterSymbols: [paramSym],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 6160, end: 6170),
            calleeName: interner.intern("plainParam"),
            args: [CallArg(type: intType)]
        )
        // Expected type is String to exercise the default simple constraint path
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: stringType, ctx: ctx)
        #expect(resolved.chosenCallee == fn)
    }

    @Test func testOverloadResolution_TypeParamReceiverWithMultipleBoundsResolvesExtension() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        types.symbolTable = symbols
        let charSeqSym = defineSymbol(kind: .class, name: "CharSequence", suffix: "cs_mb", symbols: symbols, interner: interner)
        let charSeqType = types.make(.classType(ClassType(classSymbol: charSeqSym, args: [])))
        let rSym = defineSymbol(kind: .typeParameter, name: "R", suffix: "R_mb", symbols: symbols, interner: interner)
        let rType = types.make(.typeParam(TypeParamType(symbol: rSym)))
        let cSym = defineSymbol(kind: .typeParameter, name: "C", suffix: "C_mb", symbols: symbols, interner: interner)
        symbols.setTypeParameterUpperBounds([charSeqType, rType], for: cSym)
        let cType = types.make(.typeParam(TypeParamType(symbol: cSym)))

        let isBlankFn = defineSymbol(kind: .function, name: "isBlank", suffix: "isBlank_mb", symbols: symbols, interner: interner)
        let boolType = types.make(.primitive(.boolean, .nonNull))
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: charSeqType,
                parameterTypes: [],
                returnType: boolType
            ),
            for: isBlankFn
        )

        let call = CallExpr(
            range: makeRange(start: 7000, end: 7010),
            calleeName: interner.intern("isBlank"),
            args: []
        )
        let resolved = resolver.resolveCall(
            candidates: [isBlankFn],
            call: call,
            expectedType: nil,
            implicitReceiverType: cType,
            ctx: ctx
        )
        #expect(resolved.chosenCallee == isBlankFn)
        #expect(resolved.diagnostic == nil)
    }
}

extension OverloadResolverTests {
    @Test func testResolveCallPrefersNonNullReceiverExtensionOverNullable() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType
        let nullableStringType = types.makeNullable(types.stringType)

        let nonNullExt = defineSymbol(
            kind: .function, name: "tag", suffix: "tagNonNull", symbols: symbols, interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: stringType,
                parameterTypes: [],
                returnType: intType
            ),
            for: nonNullExt
        )

        let nullableExt = defineSymbol(
            kind: .function, name: "tag", suffix: "tagNullable", symbols: symbols, interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: nullableStringType,
                parameterTypes: [],
                returnType: intType
            ),
            for: nullableExt
        )

        let call = CallExpr(
            range: makeRange(start: 706, end: 715),
            calleeName: interner.intern("tag"),
            args: []
        )
        let resolved = resolver.resolveCall(
            candidates: [nullableExt, nonNullExt],
            call: call,
            expectedType: nil,
            implicitReceiverType: stringType,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nonNullExt)
        #expect(resolved.diagnostic == nil)
    }

    @Test func testResolveCallExtensionFunctionWithParameters() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType

        let ext = defineSymbol(kind: .function, name: "extWithParams", suffix: "extWithParams", symbols: symbols, interner: interner)
        let paramX = defineSymbol(kind: .valueParameter, name: "x", suffix: "extWithParams_x", symbols: symbols, interner: interner)
        let paramY = defineSymbol(kind: .valueParameter, name: "y", suffix: "extWithParams_y", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: stringType,
                parameterTypes: [intType, intType],
                returnType: intType,
                valueParameterSymbols: [paramX, paramY]
            ),
            for: ext
        )

        let call = CallExpr(
            range: makeRange(start: 706, end: 720),
            calleeName: interner.intern("extWithParams"),
            args: [CallArg(type: intType), CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [ext],
            call: call,
            expectedType: nil,
            implicitReceiverType: stringType,
            ctx: ctx
        )
        #expect(resolved.chosenCallee == ext)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0, 1: 1])
    }
}
#endif
