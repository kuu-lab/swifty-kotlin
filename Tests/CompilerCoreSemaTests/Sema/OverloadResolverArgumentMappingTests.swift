#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension OverloadResolverTests {
    @Test
    func sourceCallArgumentRetainsLiteralAndTrailingLambdaFlags() {
        let types = TypeSystem()
        let interner = StringInterner()
        let arena = ASTArena()
        let lambdaRange = makeRange(start: 4, end: 12)
        let matchingCallRange = makeRange(start: 0, end: 12)
        let longerCallRange = makeRange(start: 0, end: 13)
        let body = arena.appendExpr(.intLiteral(1, makeRange(start: 7, end: 8)))
        let lambda = arena.appendExpr(.lambdaLiteral(params: [], body: body, range: lambdaRange))
        let member = interner.intern("member")
        let reference = arena.appendExpr(.callableRef(receiver: nil, member: member, range: lambdaRange))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)
        let label = interner.intern("arg")

        let matching = CallArg.source(
            CallArgument(label: label, isSpread: true, expr: lambda),
            type: types.intType, callRange: matchingCallRange, ast: ast,
            signedIntegerLiteral: -1, unsignedIntegerLiteral: 2
        )
        #expect(matching.label == label && matching.isSpread)
        #expect(matching.type == types.intType && matching.signedIntegerLiteral == -1 && matching.unsignedIntegerLiteral == 2)
        #expect(matching.isTrailingLambda == true && matching.isLambdaLiteral && !matching.isCallableReference)
        #expect(!matching.bindsToLastParameter)

        let notTrailing = CallArg.source(
            CallArgument(isTrailingLambda: true, expr: lambda),
            type: types.intType, callRange: longerCallRange, ast: ast
        )
        #expect(notTrailing.isTrailingLambda == false && notTrailing.isLambdaLiteral && !notTrailing.isCallableReference)
        let callable = CallArg.source(
            CallArgument(expr: reference), type: types.intType, callRange: matchingCallRange, ast: ast
        )
        #expect(callable.isTrailingLambda == false && !callable.isLambdaLiteral && callable.isCallableReference)
        for expr in [body, ExprID(rawValue: -1), ExprID(rawValue: Int32.max)] {
            let ordinary = CallArg.source(
                CallArgument(expr: expr), type: types.intType, callRange: matchingCallRange, ast: ast
            )
            #expect(ordinary.isTrailingLambda == false && !ordinary.isLambdaLiteral && !ordinary.isCallableReference)
        }
    }

    @Test
    func explicitContextLabelsPreserveSlotsAndRejectDuplicateBindings() {
        let (resolver, types, symbols, interner, _) = makeEnv()
        let label = interner.intern("scope")
        let first = defineSymbol(kind: .valueParameter, name: "scope", suffix: "firstScope", symbols: symbols, interner: interner)
        let second = defineSymbol(kind: .valueParameter, name: "scope", suffix: "secondScope", symbols: symbols, interner: interner)
        let unnamed = symbols.define(
            kind: .valueParameter,
            name: .invalid,
            fqName: [interner.intern("unnamedScope")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let signature = FunctionSignature(
            contextParameterSymbols: [.invalid, unnamed, first, second],
            contextParameterTypes: Array(repeating: types.intType, count: 4),
            parameterTypes: [],
            returnType: types.unitType
        )
        let unknown = interner.intern("other")

        let explicitMapping = resolver.explicitContextParameterArgumentMapping(
            signature: signature,
            argumentLabels: [nil, .invalid, unknown, label, nil, unknown],
            symbols: symbols
        )
        #expect(explicitMapping == [3: 2])
        #expect(resolver.explicitContextParameterArgumentMapping(
            signature: signature,
            argumentLabels: [label, unknown, label],
            symbols: symbols
        ) == nil)

        let fullMapping = resolver.buildArgumentMappings(
            signature: signature,
            callArgs: [CallArg(label: label, type: types.intType)],
            symbols: symbols,
            typeSystem: types
        )
        guard case let .success(mappings) = fullMapping else {
            Issue.record("Expected the full argument mapping to bind the context argument.")
            return
        }
        #expect(mappings.contextParameterArgumentMapping == [0: 2])
        #expect(mappings.parameterMapping.isEmpty)
    }

    @Test
    func testIndexedSetFinalValueArgumentSkipsDefaultedParameters() {
        let (fn, resolved) = resolveSyntheticIndexedSet(middleHasDefault: true)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0, 1: 2])
    }

    @Test
    func testIndexedSetFinalValueArgumentCannotSkipRequiredParameters() {
        let (_, resolved) = resolveSyntheticIndexedSet(middleHasDefault: false)

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0480")
    }

    private func resolveSyntheticIndexedSet(middleHasDefault: Bool) -> (SymbolID, ResolvedCall) {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let set = defineSymbol(kind: .function, name: "set", suffix: "indexed_set", symbols: symbols, interner: interner)
        let index = defineSymbol(
            kind: .valueParameter, name: "index", suffix: "indexed_set_index", symbols: symbols, interner: interner
        )
        let marker = defineSymbol(
            kind: .valueParameter, name: "marker", suffix: "indexed_set_marker", symbols: symbols, interner: interner
        )
        let value = defineSymbol(
            kind: .valueParameter, name: "value", suffix: "indexed_set_value", symbols: symbols, interner: interner
        )
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [intType, intType, types.stringType],
            returnType: types.unitType,
            valueParameterSymbols: [index, marker, value],
            valueParameterHasDefaultValues: [false, middleHasDefault, false]
        ), for: set)

        let resolved = resolver.resolveCall(candidates: [set], call: CallExpr(
            range: makeRange(start: 0, end: 10),
            calleeName: interner.intern("set"),
            args: [
                CallArg(type: intType),
                CallArg(type: types.stringType, bindsToLastParameter: true),
            ]
        ), expectedType: nil, ctx: ctx)
        return (set, resolved)
    }

    @Test(arguments: [false, true])
    func testCallableTrailingLambdaFailsWhenFirstParameterLacksDefault(nullableDefault: Bool) {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let callable = types.make(.functionType(FunctionType(params: [types.stringType], returnType: types.stringType)))
        let fn = defineSymbol(kind: .function, name: "callbacks", suffix: "callbacks", symbols: symbols, interner: interner)
        let first = defineSymbol(kind: .valueParameter, name: "first", suffix: "callbacks_first", symbols: symbols, interner: interner)
        let second = defineSymbol(kind: .valueParameter, name: "second", suffix: "callbacks_second", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [callable, nullableDefault ? types.makeNullable(callable) : callable],
            returnType: types.stringType,
            valueParameterSymbols: [first, second],
            valueParameterHasDefaultValues: [false, true]
        ), for: fn)
        let resolved = resolver.resolveCall(candidates: [fn], call: CallExpr(
            range: makeRange(start: 0, end: 10), calleeName: interner.intern("callbacks"),
            args: [CallArg(type: callable, isTrailingLambda: true)]
        ), expectedType: nil, ctx: ctx)
        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0480")
    }

    @Test(arguments: [
        (false, false, false, 0),
        (false, true, false, 0),
        (true, false, false, 0),
        (true, false, true, 1),
        (true, true, false, 0),
        (true, true, true, 1),
    ])
    func testCallablePositionAndTrailingLambdaWithLaterDefault(
        firstHasDefault: Bool, nullableDefault: Bool, trailing: Bool, expectedParameterIndex: Int
    ) {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let callable = types.make(.functionType(FunctionType(params: [types.stringType], returnType: types.stringType)))
        let fn = defineSymbol(kind: .function, name: "callbacks", suffix: "callbacks", symbols: symbols, interner: interner)
        let first = defineSymbol(kind: .valueParameter, name: "first", suffix: "callbacks_first", symbols: symbols, interner: interner)
        let second = defineSymbol(kind: .valueParameter, name: "second", suffix: "callbacks_second", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [callable, nullableDefault ? types.makeNullable(callable) : callable],
            returnType: types.stringType,
            valueParameterSymbols: [first, second],
            valueParameterHasDefaultValues: [firstHasDefault, true]
        ), for: fn)
        let resolved = resolver.resolveCall(candidates: [fn], call: CallExpr(
            range: makeRange(start: 0, end: 10), calleeName: interner.intern("callbacks"),
            args: [CallArg(type: callable, isTrailingLambda: trailing)]
        ), expectedType: nil, ctx: ctx)
        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: expectedParameterIndex])
    }

    @Test func testResolveCallAllowsOmittedDefaultArguments() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let fn = defineSymbol(
            kind: .function,
            name: "withDefault",
            suffix: "withDefault",
            symbols: symbols,
            interner: interner
        )
        let paramA = defineSymbol(
            kind: .valueParameter,
            name: "a",
            suffix: "withDefault_a",
            symbols: symbols,
            interner: interner
        )
        let paramB = defineSymbol(
            kind: .valueParameter,
            name: "b",
            suffix: "withDefault_b",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType, intType],
                returnType: intType,
                valueParameterSymbols: [paramA, paramB],
                valueParameterHasDefaultValues: [false, true]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 70, end: 81),
            calleeName: interner.intern("withDefault"),
            args: [CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0])
    }

    @Test func testResolveCallSupportsNamedArgumentsAndParameterMapping() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let fn = defineSymbol(
            kind: .function,
            name: "named",
            suffix: "named",
            symbols: symbols,
            interner: interner
        )
        let paramX = defineSymbol(
            kind: .valueParameter,
            name: "x",
            suffix: "named_x",
            symbols: symbols,
            interner: interner
        )
        let paramFlag = defineSymbol(
            kind: .valueParameter,
            name: "flag",
            suffix: "named_flag",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType, boolType],
                returnType: boolType,
                valueParameterSymbols: [paramX, paramFlag]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 82, end: 99),
            calleeName: interner.intern("named"),
            args: [
                CallArg(label: interner.intern("flag"), type: boolType),
                CallArg(label: interner.intern("x"), type: intType),
            ]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 1, 1: 0])
    }

    @Test func testResolveCallSupportsMixedPositionalAndNamedArguments() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let fn = defineSymbol(
            kind: .function,
            name: "mix",
            suffix: "mix",
            symbols: symbols,
            interner: interner
        )
        let paramX = defineSymbol(
            kind: .valueParameter,
            name: "x",
            suffix: "mix_x",
            symbols: symbols,
            interner: interner
        )
        let paramFlag = defineSymbol(
            kind: .valueParameter,
            name: "flag",
            suffix: "mix_flag",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType, boolType],
                returnType: boolType,
                valueParameterSymbols: [paramX, paramFlag]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 95, end: 114),
            calleeName: interner.intern("mix"),
            args: [
                CallArg(type: intType),
                CallArg(label: interner.intern("flag"), type: boolType),
            ]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0, 1: 1])
    }

    @Test func testResolveCallRejectsPositionalArgumentAfterNamedArgument() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let fn = defineSymbol(
            kind: .function,
            name: "mixBad",
            suffix: "mixBad",
            symbols: symbols,
            interner: interner
        )
        let paramX = defineSymbol(
            kind: .valueParameter,
            name: "x",
            suffix: "mixBad_x",
            symbols: symbols,
            interner: interner
        )
        let paramFlag = defineSymbol(
            kind: .valueParameter,
            name: "flag",
            suffix: "mixBad_flag",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType, boolType],
                returnType: boolType,
                valueParameterSymbols: [paramX, paramFlag]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 115, end: 137),
            calleeName: interner.intern("mixBad"),
            args: [
                CallArg(label: interner.intern("flag"), type: boolType),
                CallArg(type: intType),
            ]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0002")
    }

    @Test func testResolveCallSupportsTrailingVarargMapping() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let fn = defineSymbol(
            kind: .function,
            name: "varargFn",
            suffix: "varargFn",
            symbols: symbols,
            interner: interner
        )
        let paramHead = defineSymbol(
            kind: .valueParameter,
            name: "head",
            suffix: "vararg_head",
            symbols: symbols,
            interner: interner
        )
        let paramTail = defineSymbol(
            kind: .valueParameter,
            name: "tail",
            suffix: "vararg_tail",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType, intType],
                returnType: intType,
                valueParameterSymbols: [paramHead, paramTail],
                valueParameterIsVararg: [false, true]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 100, end: 119),
            calleeName: interner.intern("varargFn"),
            args: [CallArg(type: intType), CallArg(type: intType), CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0, 1: 1, 2: 1])
    }

    @Test func testResolveCallSupportsNonTrailingVarargWithNamedTail() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let fn = defineSymbol(
            kind: .function,
            name: "nonTrailingVararg",
            suffix: "nonTrailingVararg",
            symbols: symbols,
            interner: interner
        )
        let paramNums = defineSymbol(
            kind: .valueParameter,
            name: "nums",
            suffix: "nonTrailingVararg_nums",
            symbols: symbols,
            interner: interner
        )
        let paramTail = defineSymbol(
            kind: .valueParameter,
            name: "tail",
            suffix: "nonTrailingVararg_tail",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType, boolType],
                returnType: boolType,
                valueParameterSymbols: [paramNums, paramTail],
                valueParameterIsVararg: [true, false]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 138, end: 170),
            calleeName: interner.intern("nonTrailingVararg"),
            args: [
                CallArg(type: intType),
                CallArg(type: intType),
                CallArg(label: interner.intern("tail"), type: boolType),
            ]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0, 1: 0, 2: 1])
    }

    @Test func testResolveCallRejectsSpreadArgumentForNonVarargParameter() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let fn = defineSymbol(
            kind: .function,
            name: "spreadBad",
            suffix: "spreadBad",
            symbols: symbols,
            interner: interner
        )
        let paramX = defineSymbol(
            kind: .valueParameter,
            name: "x",
            suffix: "spreadBad_x",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [intType],
                returnType: intType,
                valueParameterSymbols: [paramX]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 171, end: 188),
            calleeName: interner.intern("spreadBad"),
            args: [CallArg(isSpread: true, type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0002")
    }

    @Test func testResolveCallAcceptsGenericWithSatisfiedUpperBound() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let typeParamSymbol = defineSymbol(
            kind: .typeParameter,
            name: "T",
            suffix: "bound_ok_T",
            symbols: symbols,
            interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(symbol: typeParamSymbol, nullability: .nonNull)))

        let generic = defineSymbol(
            kind: .function,
            name: "bounded",
            suffix: "bound_ok",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [typeParamType],
                returnType: typeParamType,
                typeParameterSymbols: [typeParamSymbol],
                typeParameterUpperBounds: [anyType]
            ),
            for: generic
        )

        let call = CallExpr(
            range: makeRange(start: 200, end: 210),
            calleeName: interner.intern("bounded"),
            args: [CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [generic],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == generic)
        #expect(resolved.diagnostic == nil)
    }

    @Test func testResolveCallRejectsGenericWithViolatedUpperBound() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let typeParamSymbol = defineSymbol(
            kind: .typeParameter,
            name: "T",
            suffix: "bound_bad_T",
            symbols: symbols,
            interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(symbol: typeParamSymbol, nullability: .nonNull)))

        let generic = defineSymbol(
            kind: .function,
            name: "bounded",
            suffix: "bound_bad",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [typeParamType],
                returnType: typeParamType,
                typeParameterSymbols: [typeParamSymbol],
                typeParameterUpperBounds: [boolType]
            ),
            for: generic
        )

        let call = CallExpr(
            range: makeRange(start: 211, end: 220),
            calleeName: interner.intern("bounded"),
            args: [CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [generic],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-BOUND")
    }

    // MARK: - Advanced Named Arguments Tests

    // Named arguments with 3 parameters reordered out of order.
}
#endif
