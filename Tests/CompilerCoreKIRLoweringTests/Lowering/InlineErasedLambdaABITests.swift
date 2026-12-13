#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineErasedLambdaABITests {
    @Test(arguments: [false, true])
    func preservesParameterTypeOfAlreadyUnboxedImportedArgument(nullable: Bool) {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "UnboxedInlineArgument", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let input = arena.appendTemporary(type: types.nullableAnyType)
        let untyped = arena.appendTemporary(type: nil)
        let parameterType = nullable ? types.makeNullable(types.charType) : types.charType
        let lambda = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("callback"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 101), type: parameterType)],
            returnType: types.unitType, body: [], isSuspend: false, isInline: true
        )
        var body = KIRLoweringEmitContext()
        body.append(.call(
            callee: interner.intern("kk_unbox_char_static"), arguments: [input],
            result: untyped, canThrow: false
        ))
        let normalized = InlineErasedLambdaABI.unboxErasedLambdaArguments(
            arguments: [untyped], lambdaFunction: lambda, module: module, ctx: ctx,
            erasedCallConvention: true, into: &body
        )
        #expect(normalized.count == 1)
        #expect(normalized[0] != untyped)
        #expect(arena.exprType(untyped) == nil)
        #expect(arena.exprType(normalized[0]) == parameterType)
        #expect(body.contains {
            if case let .copy(from, to) = $0 { return from == untyped && to == normalized[0] }
            return false
        })
    }

    @Test
    func nullableStringArgumentsUseNullAwareErasedSlotBridge() {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "NullableStringInlineABI", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let nullable = arena.appendTemporary(type: types.makeNullable(types.stringType))
        let target = KIRFunction(
            symbol: SymbolID(rawValue: 40), name: interner.intern("acceptErased"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 41), type: types.nullableAnyType)],
            returnType: types.unitType, body: [], isSuspend: false, isInline: true
        )
        var directBody = KIRLoweringEmitContext()
        let direct = InlineErasedLambdaABI.boxPrimitiveArgumentsForErasedParameters(
            arguments: [nullable], inlineTarget: target, module: module, ctx: ctx, into: &directBody
        )
        #expect(direct.count == 1)
        #expect(arena.exprType(direct[0]) == types.nullableAnyType)
        #expect(directBody.contains {
            if case let .copy(from, to) = $0 { return from == nullable && to == direct[0] }
            return false
        })

        var boundBody = KIRLoweringEmitContext()
        let bound = InlineErasedLambdaABI.bindStringArgumentToErasedParameter(
            nullable, parameterType: types.nullableAnyType, module: module, ctx: ctx, into: &boundBody
        )
        #expect(arena.exprType(bound) == types.nullableAnyType)
        #expect(boundBody.contains {
            if case let .copy(from, to) = $0 { return from == nullable && to == bound }
            return false
        })
    }

    @Test
    func nestedCallbackDoesNotBorrowTheOuterMessageReturnType() {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "NestedCallback", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let message = SymbolID(rawValue: 31)
        let nestedContains = SymbolID(rawValue: 32)
        let target = KIRFunction(
            symbol: SymbolID(rawValue: 30), name: interner.intern("outer"),
            params: [KIRParameter(symbol: message, type: types.make(.functionType(FunctionType(
                params: [], returnType: types.stringType
            ))))],
            returnType: types.unitType, body: [], isSuspend: false, isInline: true
        )
        // A nested inline helper's Boolean callback retains its own symbol
        // after expansion. It is distinct from outer's sole String callback.
        #expect(InlineErasedLambdaABI.importedLambdaInvokeReturnType(
            inlineTarget: target, invokedParameter: nestedContains, typeSubstitution: nil, ctx: ctx
        ) == nil)
        #expect(InlineErasedLambdaABI.importedLambdaInvokeReturnType(
            inlineTarget: target, invokedParameter: message, typeSubstitution: nil, ctx: ctx
        ) == types.stringType)
    }

    @Test
    func importedLambdaReturnSelectionUsesParameterOrderAndOnlyFallsBackWithoutASymbol() {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "ImportedLambdaReturnSelection", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let ordinary = KIRParameter(symbol: SymbolID(rawValue: 42), type: types.intType)
        let firstSymbol = SymbolID(rawValue: 0)
        let secondSymbol = SymbolID(rawValue: .min)
        let genericSymbol = SymbolID(rawValue: 43)
        let genericType = types.make(.typeParam(TypeParamType(symbol: genericSymbol)))
        let typeVariable = TypeVarID(rawValue: 0)
        let substitution = InlineTypeSubstitution(
            substitution: [typeVariable: types.longType],
            typeVarBySymbol: [genericSymbol: typeVariable]
        )

        func callback(_ symbol: SymbolID, returning returnType: TypeID) -> KIRParameter {
            KIRParameter(symbol: symbol, type: types.make(.functionType(FunctionType(
                params: [], returnType: returnType
            ))))
        }

        func select(_ params: [KIRParameter], invoking symbol: SymbolID?) -> TypeID? {
            let target = KIRFunction(
                symbol: SymbolID(rawValue: 40), name: interner.intern("invokeCallbacks"),
                params: params, returnType: types.unitType, body: [], isSuspend: false, isInline: true
            )
            return InlineErasedLambdaABI.importedLambdaInvokeReturnType(
                inlineTarget: target, invokedParameter: symbol, typeSubstitution: substitution, ctx: ctx
            )
        }

        let first = callback(firstSymbol, returning: types.stringType)
        let second = callback(secondSymbol, returning: genericType)
        let duplicate = callback(firstSymbol, returning: types.booleanType)
        #expect(select([ordinary], invoking: nil) == nil)
        #expect(select([ordinary, second], invoking: nil) == types.longType)
        #expect(select([ordinary, first], invoking: firstSymbol) == types.stringType)
        #expect(select([ordinary, first], invoking: ordinary.symbol) == nil)
        #expect(select([first, second], invoking: nil) == nil)
        #expect(select([first, second], invoking: secondSymbol) == types.longType)
        #expect(select([first, second], invoking: .invalid) == nil)
        #expect(select([first, duplicate], invoking: firstSymbol) == types.stringType)
    }

    @Test
    func detectsOnlyImportedHigherOrderInlineBodies() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let package = interner.intern("inlineABI")
        let callbackType = types.make(.functionType(FunctionType(
            params: [types.intType],
            returnType: types.intType
        )))

        func define(_ name: String, flags: SymbolFlags) -> SymbolID {
            let internedName = interner.intern(name)
            return symbols.define(
                kind: .function,
                name: internedName,
                fqName: [package, internedName],
                declSite: nil,
                visibility: .public,
                flags: flags
            )
        }

        let importedHOF = define("importedHOF", flags: [.inlineFunction, .importedLibrary])
        let importedNonHOF = define("importedNonHOF", flags: [.inlineFunction, .importedLibrary])
        let localHOF = define("localHOF", flags: [.inlineFunction])
        let sema = makeSemaModule(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineErasedLambdaABI",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )

        let importedHOFTarget = KIRFunction(
            symbol: importedHOF,
            name: interner.intern("importedHOF"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 1), type: callbackType)],
            returnType: types.unitType,
            body: [],
            isSuspend: false,
            isInline: true
        )
        let importedNonHOFTarget = KIRFunction(
            symbol: importedNonHOF,
            name: interner.intern("importedNonHOF"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 2), type: types.intType)],
            returnType: types.unitType,
            body: [],
            isSuspend: false,
            isInline: true
        )
        let localHOFTarget = KIRFunction(
            symbol: localHOF,
            name: interner.intern("localHOF"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 3), type: callbackType)],
            returnType: types.unitType,
            body: [],
            isSuspend: false,
            isInline: true
        )

        #expect(InlineErasedLambdaABI.usesErasedLambdaABI(importedHOFTarget, ctx: ctx))
        #expect(!InlineErasedLambdaABI.usesErasedLambdaABI(importedNonHOFTarget, ctx: ctx))
        #expect(!InlineErasedLambdaABI.usesErasedLambdaABI(localHOFTarget, ctx: ctx))
    }

    @Test
    func preservesPrimitiveNullableAndErasedGenericArgumentBoundaries() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let genericSymbol = symbols.define(
            kind: .typeParameter,
            name: interner.intern("T"),
            fqName: [interner.intern("inlineABI"), interner.intern("T")],
            declSite: nil,
            visibility: .private
        )
        let genericType = types.make(.typeParam(TypeParamType(symbol: genericSymbol)))
        let nullableIntType = types.makeNullable(types.intType)
        let nullableLongType = types.makeNullable(types.longType)
        let sema = makeSemaModule(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineErasedLambdaABI",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let lambda = KIRFunction(
            symbol: SymbolID(rawValue: 10),
            name: interner.intern("lambda"),
            params: [
                KIRParameter(symbol: SymbolID(rawValue: 11), type: types.intType),
                KIRParameter(symbol: SymbolID(rawValue: 12), type: nullableIntType),
                KIRParameter(symbol: SymbolID(rawValue: 13), type: genericType),
                KIRParameter(symbol: SymbolID(rawValue: 14), type: nullableLongType),
            ],
            returnType: types.intType,
            body: [],
            isSuspend: false,
            isInline: false
        )
        let erasedArguments = [
            arena.appendTemporary(),
            arena.appendTemporary(),
            arena.appendTemporary(),
            arena.appendTemporary(),
        ]
        var body = KIRLoweringEmitContext()
        let unboxedArguments = InlineErasedLambdaABI.unboxErasedLambdaArguments(
            arguments: erasedArguments,
            lambdaFunction: lambda,
            module: module,
            ctx: ctx,
            erasedCallConvention: true,
            into: &body
        )

        #expect(unboxedArguments[0] != erasedArguments[0])
        // Nullable primitives use sentinel-aware unboxing at erased boundaries.
        #expect(unboxedArguments[1] != erasedArguments[1])
        #expect(arena.exprType(unboxedArguments[1]) == nullableIntType)
        // An erased argument bound to a type-parameter parameter keeps the
        // declared type on a typed copy so a later smart cast can still unbox it.
        #expect(unboxedArguments[2] != erasedArguments[2])
        #expect(arena.exprType(unboxedArguments[2]) == genericType)
        // A Long? parameter keeps box-or-sentinel form: kk_unbox_long on a boxed
        // Long.MIN_VALUE would emit the null sentinel's bits, so the boundary
        // normalizes through kk_box_long instead (KUU-3661).
        #expect(unboxedArguments[3] != erasedArguments[3])
        #expect(arena.exprType(unboxedArguments[3]) == nullableLongType)
        #expect(callNames(in: body, interner: interner) == [
            LoweringTestRuntime.name("unbox_int"), LoweringTestRuntime.name("unbox_int"),
            LoweringTestRuntime.name("box_long"),
        ])

        let returnedInt = arena.appendExpr(.intLiteral(7), type: types.intType)
        let erasedResult = arena.appendTemporary(type: types.anyType)
        let boxedResult = InlineErasedLambdaABI.boxErasedLambdaResultIfNeeded(
            returnedExpr: returnedInt,
            result: erasedResult,
            module: module,
            ctx: ctx,
            into: &body
        )
        #expect(boxedResult != returnedInt)
        #expect(callNames(in: body, interner: interner).last == LoweringTestRuntime.name("box_int"))

        // An identity callback can return its unboxed nullable argument.
        let nullableResult = arena.appendTemporary(type: types.nullableAnyType)
        let boxedNullable = InlineErasedLambdaABI.boxErasedLambdaResultIfNeeded(
            returnedExpr: unboxedArguments[1],
            result: nullableResult,
            module: module,
            ctx: ctx,
            into: &body
        )
        #expect(boxedNullable != unboxedArguments[1])
        #expect(arena.exprType(boxedNullable) == types.nullableAnyType)
        #expect(callNames(in: body, interner: interner).last == LoweringTestRuntime.name("box_int"))
    }

    @Test
    func reErasesSubstitutedArgumentsAndUnboxesPrimitiveResults() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let package = interner.intern("inlineABI")
        let genericSymbol = symbols.define(
            kind: .typeParameter,
            name: interner.intern("T"),
            fqName: [package, interner.intern("T")],
            declSite: nil,
            visibility: .private
        )
        let genericType = types.make(.typeParam(TypeParamType(symbol: genericSymbol)))
        let nullableIntType = types.makeNullable(types.intType)
        let callbackType = types.make(.functionType(FunctionType(
            params: [types.intType],
            returnType: types.intType
        )))
        let sema = makeSemaModule(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineErasedLambdaABI",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let callable = arena.appendTemporary(type: callbackType)
        let originalErased = arena.appendTemporary(type: genericType)
        let loweredInt = arena.appendExpr(.intLiteral(2), type: types.intType)
        let nullable = arena.appendExpr(.intLiteral(3), type: nullableIntType)
        var body = KIRLoweringEmitContext()

        let loweredInvokeArguments = InlineErasedLambdaABI.boxSubstitutedErasedArguments(
            originalArguments: [callable, originalErased, nullable],
            loweredArguments: [callable, loweredInt, nullable],
            module: module,
            ctx: ctx,
            into: &body
        )
        #expect(loweredInvokeArguments[0] == callable)
        #expect(loweredInvokeArguments[1] != loweredInt)
        #expect(loweredInvokeArguments[2] == nullable)
        #expect(callNames(in: body, interner: interner) == [LoweringTestRuntime.name("box_int")])

        let target = KIRFunction(
            symbol: SymbolID(rawValue: 20),
            name: interner.intern("acceptErased"),
            params: [
                KIRParameter(symbol: SymbolID(rawValue: 21), type: types.anyType),
                KIRParameter(symbol: SymbolID(rawValue: 22), type: nullableIntType),
                KIRParameter(symbol: SymbolID(rawValue: 23), type: genericType),
            ],
            returnType: types.unitType,
            body: [],
            isSuspend: false,
            isInline: true
        )
        let directArguments = InlineErasedLambdaABI.boxPrimitiveArgumentsForErasedParameters(
            arguments: [loweredInt, nullable, originalErased],
            inlineTarget: target,
            module: module,
            ctx: ctx,
            into: &body
        )
        #expect(directArguments[0] != loweredInt)
        #expect(directArguments[1] == nullable)
        #expect(directArguments[2] == originalErased)
        #expect(callNames(in: body, interner: interner).filter { $0 == LoweringTestRuntime.name("box_int") }.count == 2)

        let originalResult = arena.appendTemporary(type: genericType)
        let loweredResult = arena.appendTemporary(type: types.intType)
        let unboxCallee = InlineErasedLambdaABI.substitutedErasedResultUnboxingCallee(
            originalResult: originalResult,
            loweredResult: loweredResult,
            expectedType: nil,
            module: module,
            ctx: ctx
        )
        #expect(unboxCallee == LoweringTestRuntime.callee("unbox_int", interner: interner))

        let nullableUnboxCallee = InlineErasedLambdaABI.substitutedErasedResultUnboxingCallee(
            originalResult: originalResult,
            loweredResult: loweredResult,
            expectedType: nullableIntType,
            module: module,
            ctx: ctx
        )
        #expect(nullableUnboxCallee == nil)
    }

    @Test
    func unboxesErasedInvokeResultsBeforeFloatingPointOperators() {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineErasedLambdaABI",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let invokeResult = arena.appendTemporary()
        let other = arena.appendExpr(.floatLiteral(1), type: types.floatType)
        let invokeCallee = LoweringTestRuntime.callee("function_invoke", interner: interner)
        var body = KIRLoweringEmitContext([
            .call(
                callee: invokeCallee,
                arguments: [],
                result: invokeResult,
                canThrow: false
            ),
        ])

        let normalized = InlineErasedLambdaABI.unboxErasedArithmeticArgumentsIfNeeded(
            callee: LoweringTestRuntime.callee("op_fadd", interner: interner),
            arguments: [invokeResult, other],
            module: module,
            ctx: ctx,
            into: &body
        )
        #expect(normalized[0] != invokeResult)
        #expect(normalized[1] == other)
        #expect(callNames(in: body, interner: interner).last == LoweringTestRuntime.name("unbox_float"))
    }

    @Test(arguments: [PrimitiveType.float, .double])
    func unboxesSplicedLambdaResultsBeforeFloatingPointOperators(primitive: PrimitiveType) {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(
            symbols: SymbolTable(),
            types: types,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineErasedLambdaABI",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let primitiveType = types.make(.primitive(primitive, .nonNull))
        let returned = arena.appendTemporary(type: primitiveType)
        let erasedResult = arena.appendTemporary()
        var body = KIRLoweringEmitContext()
        let boxed = InlineErasedLambdaABI.boxErasedLambdaResultIfNeeded(
            returnedExpr: returned,
            result: erasedResult,
            module: module,
            ctx: ctx,
            erasedCallConvention: true,
            into: &body
        )
        #expect(boxed != returned)

        let normalized = InlineErasedLambdaABI.unboxErasedArithmeticArgumentsIfNeeded(
            callee: interner.intern(primitive == .float ? LoweringTestRuntime.name("op_fadd") : LoweringTestRuntime.name("op_dadd")),
            arguments: [boxed, returned],
            module: module,
            ctx: ctx,
            into: &body
        )
        #expect(normalized[0] != boxed)
        #expect(arena.exprType(normalized[0]) == primitiveType)
        #expect(normalized[1] == returned)
        #expect(callNames(in: body, interner: interner).last == (primitive == .float ? LoweringTestRuntime.name("unbox_float") : LoweringTestRuntime.name("unbox_double")))
    }

    @Test
    func unboxesErasedStringResultAfterGenericInlineCall() {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let genericSymbol = symbols.define(
            kind: .typeParameter,
            name: interner.intern("R"),
            fqName: [interner.intern("inlineABI"), interner.intern("R")],
            declSite: nil,
            visibility: .private
        )
        let genericType = types.make(.typeParam(TypeParamType(symbol: genericSymbol)))
        let sema = makeSemaModule(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineErasedLambdaABI",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let inlineTarget = KIRFunction(
            symbol: SymbolID(rawValue: 40),
            name: interner.intern("genericCall"),
            params: [],
            returnType: genericType,
            body: [],
            isSuspend: false,
            isInline: true
        )
        let returned = arena.appendTemporary(type: genericType)
        let specializedResult = arena.appendTemporary(type: types.stringType)
        var body = KIRLoweringEmitContext()

        let unboxed = InlineErasedLambdaABI.unboxErasedInlineResultIfNeeded(
            returnedExpr: returned,
            result: specializedResult,
            inlineTarget: inlineTarget,
            module: module,
            ctx: ctx,
            into: &body
        )

        #expect(unboxed != returned)
        #expect(arena.exprType(unboxed) == types.stringType)
        #expect(callNames(in: body, interner: interner) == ["kk_string_to_flat"])
    }

    private func callNames(in body: KIRLoweringEmitContext, interner: StringInterner) -> [String] {
        body.instructions.compactMap { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else {
                return nil
            }
            return interner.resolve(callee)
        }
    }
}
#endif
