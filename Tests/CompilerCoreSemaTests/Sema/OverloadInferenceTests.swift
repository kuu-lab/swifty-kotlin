#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension OverloadResolverTests {
    // MARK: - Unified Generic Type Inference (P5-85 / P5-126)

    // P5-126: fun <T> id(x: T): T – infer T = Int from id(42)
    // (Already covered by testResolveCallInfersGenericTypeArgumentFromParameter but
    //  included here for completeness of the unified test suite.)
    @Test func testUnifiedInference_SimpleIdentityFunction() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "uid_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let fn = defineSymbol(kind: .function, name: "id", suffix: "uid_id", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [tType], returnType: tType, typeParameterSymbols: [tSym]),
            for: fn
        )

        let call = CallExpr(range: makeRange(start: 5000, end: 5010), calleeName: interner.intern("id"), args: [CallArg(type: intType)])
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: intType, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // P5-85: fun <T> listOf(vararg elements: T): List<T> – infer T = Int from listOf(1, 2, 3)
    @Test func testUnifiedInference_VarargUniformElementType() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "uva_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listClassSym = defineSymbol(kind: .class, name: "List", suffix: "uva_List", symbols: symbols, interner: interner)
        let listOfT = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(tType)])))
        let fn = defineSymbol(kind: .function, name: "listOf", suffix: "uva_listOf", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "elements", suffix: "uva_elements", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [tType],
                returnType: listOfT,
                valueParameterSymbols: [paramSym],
                valueParameterIsVararg: [true],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        // listOf(1, 2, 3)
        let call = CallExpr(
            range: makeRange(start: 5020, end: 5030),
            calleeName: interner.intern("listOf"),
            args: [CallArg(type: intType), CallArg(type: intType), CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // P5-85: listOf(1, "a") – mixed types → T = Any via LUB
    @Test func testUnifiedInference_VarargMixedElementTypeLUB() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "uvx_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listClassSym = defineSymbol(kind: .class, name: "List", suffix: "uvx_List", symbols: symbols, interner: interner)
        let listOfT = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(tType)])))
        let fn = defineSymbol(kind: .function, name: "listOf", suffix: "uvx_listOf", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "elements", suffix: "uvx_elements", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [tType],
                returnType: listOfT,
                valueParameterSymbols: [paramSym],
                valueParameterIsVararg: [true],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        // listOf(1, "a") → T = Any? (LUB of Int, String)
        let call = CallExpr(
            range: makeRange(start: 5040, end: 5050),
            calleeName: interner.intern("listOf"),
            args: [CallArg(type: intType), CallArg(type: stringType)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        // LUB(Int, String) = Any (anyType) because the LUB implementation
        // returns anyType when all types are non-null and satisfy isSubtype($0, anyType).
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == types.anyType)
    }

    // P5-85: listOf<Int>(1, 2) – explicit type argument overrides inference
    @Test func testUnifiedInference_ExplicitTypeArgWithVararg() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "uex_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listClassSym = defineSymbol(kind: .class, name: "List", suffix: "uex_List", symbols: symbols, interner: interner)
        let listOfT = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(tType)])))
        let fn = defineSymbol(kind: .function, name: "listOf", suffix: "uex_listOf", symbols: symbols, interner: interner)
        let paramSym = defineSymbol(kind: .valueParameter, name: "elements", suffix: "uex_elements", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [tType],
                returnType: listOfT,
                valueParameterSymbols: [paramSym],
                valueParameterIsVararg: [true],
                typeParameterSymbols: [tSym]
            ),
            for: fn
        )

        // listOf<Int>(1, 2) – explicit type arg Int consistent with elements
        let call = CallExpr(
            range: makeRange(start: 5060, end: 5070),
            calleeName: interner.intern("listOf"),
            args: [CallArg(type: intType), CallArg(type: intType)],
            explicitTypeArgs: [intType]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // P5-126: fun <T> unwrap(list: List<T>): T – infer T = Int from List<Int> argument
    @Test func testUnifiedInference_InferTypeArgFromNestedClassTypeParameter() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "unw_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listClassSym = defineSymbol(kind: .class, name: "List", suffix: "unw_List", symbols: symbols, interner: interner)
        let listOfT = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(tType)])))
        let listOfInt = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(intType)])))

        let fn = defineSymbol(kind: .function, name: "unwrap", suffix: "unw_unwrap", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [listOfT], returnType: tType, typeParameterSymbols: [tSym]),
            for: fn
        )

        // unwrap(listOf(1, 2)) where arg type is List<Int>
        let call = CallExpr(
            range: makeRange(start: 5080, end: 5090),
            calleeName: interner.intern("unwrap"),
            args: [CallArg(type: listOfInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: intType, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // P5-126: fun <T> wrap(x: T): List<T> – expected type List<Int> backward inference
    @Test func testUnifiedInference_BackwardInferenceFromExpectedType() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "bck_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listClassSym = defineSymbol(kind: .class, name: "List", suffix: "bck_List", symbols: symbols, interner: interner)
        let listOfT = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(tType)])))
        let listOfInt = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(intType)])))

        let fn = defineSymbol(kind: .function, name: "wrap", suffix: "bck_wrap", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [tType], returnType: listOfT, typeParameterSymbols: [tSym]),
            for: fn
        )

        // val x: List<Int> = wrap(42)
        let call = CallExpr(
            range: makeRange(start: 5100, end: 5110),
            calleeName: interner.intern("wrap"),
            args: [CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: listOfInt, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // P5-126: fun <K, V> mapOf(k: K, v: V): Map<K, V> – multiple type params
    @Test func testUnifiedInference_MultipleTypeParamsFromNestedClassType() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let stringType = types.stringType
        let intType = types.make(.primitive(.int, .nonNull))
        let kSym = defineSymbol(kind: .typeParameter, name: "K", suffix: "mtp_K", symbols: symbols, interner: interner)
        let vSym = defineSymbol(kind: .typeParameter, name: "V", suffix: "mtp_V", symbols: symbols, interner: interner)
        let kType = types.make(.typeParam(TypeParamType(symbol: kSym)))
        let vType = types.make(.typeParam(TypeParamType(symbol: vSym)))
        let mapClassSym = defineSymbol(kind: .class, name: "Map", suffix: "mtp_Map", symbols: symbols, interner: interner)
        let mapKV = types.make(.classType(ClassType(classSymbol: mapClassSym, args: [.invariant(kType), .invariant(vType)])))

        let fn = defineSymbol(kind: .function, name: "mapOf", suffix: "mtp_mapOf", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [kType, vType], returnType: mapKV, typeParameterSymbols: [kSym, vSym]),
            for: fn
        )

        // mapOf("key", 42) → K = String, V = Int
        let call = CallExpr(
            range: makeRange(start: 5120, end: 5130),
            calleeName: interner.intern("mapOf"),
            args: [CallArg(type: stringType), CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments.count == 2)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == stringType)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 1)] == intType)
    }

    // P5-126: backward inference from expected Map<String, Int> for return type Map<K, V>
    @Test func testUnifiedInference_BackwardInferenceMultipleTypeParamsFromExpectedType() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let stringType = types.stringType
        let intType = types.make(.primitive(.int, .nonNull))
        let kSym = defineSymbol(kind: .typeParameter, name: "K", suffix: "bmt_K", symbols: symbols, interner: interner)
        let vSym = defineSymbol(kind: .typeParameter, name: "V", suffix: "bmt_V", symbols: symbols, interner: interner)
        let kType = types.make(.typeParam(TypeParamType(symbol: kSym)))
        let vType = types.make(.typeParam(TypeParamType(symbol: vSym)))
        let mapClassSym = defineSymbol(kind: .class, name: "Map", suffix: "bmt_Map", symbols: symbols, interner: interner)
        let mapKV = types.make(.classType(ClassType(classSymbol: mapClassSym, args: [.invariant(kType), .invariant(vType)])))
        let mapStringInt = types.make(.classType(ClassType(classSymbol: mapClassSym, args: [.invariant(stringType), .invariant(intType)])))

        let fn = defineSymbol(kind: .function, name: "emptyMap", suffix: "bmt_emptyMap", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: mapKV, typeParameterSymbols: [kSym, vSym]),
            for: fn
        )

        // val m: Map<String, Int> = emptyMap()
        let call = CallExpr(
            range: makeRange(start: 5140, end: 5150),
            calleeName: interner.intern("emptyMap"),
            args: []
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: mapStringInt, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == stringType)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 1)] == intType)
    }

    // P5-126: Inference failure when no constraints exist → KSWIFTK-SEMA-INFER diagnostic
    @Test func testUnifiedInference_FailureEmitsInferDiagnostic() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "inf_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listClassSym = defineSymbol(kind: .class, name: "List", suffix: "inf_List", symbols: symbols, interner: interner)
        let listOfT = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(tType)])))

        let fn = defineSymbol(kind: .function, name: "emptyList", suffix: "inf_emptyList", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: listOfT, typeParameterSymbols: [tSym]),
            for: fn
        )

        // emptyList() with no expected type → cannot infer T
        let call = CallExpr(
            range: makeRange(start: 5160, end: 5170),
            calleeName: interner.intern("emptyList"),
            args: []
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-INFER")
    }

    // A null literal has type Nothing?. For a nullable parameter T?, retain
    // Nothing as the lower bound so a null-only call infers T = Nothing.
    @Test func testUnifiedInference_NullLiteralUsesNothingAsLowerBound() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "null_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym, nullability: .nonNull)))
        let nullableTType = types.make(.typeParam(TypeParamType(symbol: tSym, nullability: .nullable)))
        let fn = defineSymbol(kind: .function, name: "requireNotNull", suffix: "null_requireNotNull", symbols: symbols, interner: interner)
        symbols.setTypeParameterUpperBounds([types.anyType], for: tSym)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [nullableTType],
                returnType: tType,
                typeParameterSymbols: [tSym],
                typeParameterUpperBoundsList: [[types.anyType]]
            ),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 5170, end: 5180),
            calleeName: interner.intern("requireNotNull"),
            args: [CallArg(type: types.nullableNothingType)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == types.nothingType)
    }

    // P5-126: fun <T> transform(list: List<T>, f: (T) -> T): List<T>
    // Infer T = Int from List<Int> argument, with function type param.
    @Test func testUnifiedInference_FunctionTypeParameterDecomposition() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "ftp_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let listClassSym = defineSymbol(kind: .class, name: "List", suffix: "ftp_List", symbols: symbols, interner: interner)
        let listOfT = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(tType)])))
        let listOfInt = types.make(.classType(ClassType(classSymbol: listClassSym, args: [.invariant(intType)])))
        let tToT = types.make(.functionType(FunctionType(params: [tType], returnType: tType)))
        let intToInt = types.make(.functionType(FunctionType(params: [intType], returnType: intType)))

        let fn = defineSymbol(kind: .function, name: "transform", suffix: "ftp_transform", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [listOfT, tToT], returnType: listOfT, typeParameterSymbols: [tSym]),
            for: fn
        )

        // transform(listOf(1), { it + 1 }) where args are List<Int> and (Int) -> Int
        let call = CallExpr(
            range: makeRange(start: 5180, end: 5190),
            calleeName: interner.intern("transform"),
            args: [CallArg(type: listOfInt), CallArg(type: intToInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // P5-126: Covariant (out T) decomposition – List<out T> parameter
    @Test func testUnifiedInference_CovariantTypeArgDecomposition() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "cov_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let producerSym = defineSymbol(kind: .class, name: "Producer", suffix: "cov_Producer", symbols: symbols, interner: interner)
        let producerOfT = types.make(.classType(ClassType(classSymbol: producerSym, args: [.out(tType)])))
        let producerOfInt = types.make(.classType(ClassType(classSymbol: producerSym, args: [.out(intType)])))

        let fn = defineSymbol(kind: .function, name: "consume", suffix: "cov_consume", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [producerOfT], returnType: tType, typeParameterSymbols: [tSym]),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 5200, end: 5210),
            calleeName: interner.intern("consume"),
            args: [CallArg(type: producerOfInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }

    // P5-126: Contravariant (in T) decomposition – Consumer<in T> parameter
    @Test func testUnifiedInference_ContravariantTypeArgDecomposition() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let tSym = defineSymbol(kind: .typeParameter, name: "T", suffix: "con_T", symbols: symbols, interner: interner)
        let tType = types.make(.typeParam(TypeParamType(symbol: tSym)))
        let consumerSym = defineSymbol(kind: .class, name: "Consumer", suffix: "con_Consumer", symbols: symbols, interner: interner)
        let consumerOfT = types.make(.classType(ClassType(classSymbol: consumerSym, args: [.in(tType)])))
        let consumerOfInt = types.make(.classType(ClassType(classSymbol: consumerSym, args: [.in(intType)])))

        let fn = defineSymbol(kind: .function, name: "provide", suffix: "con_provide", symbols: symbols, interner: interner)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [consumerOfT], returnType: tType, typeParameterSymbols: [tSym]),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 5220, end: 5230),
            calleeName: interner.intern("provide"),
            args: [CallArg(type: consumerOfInt)]
        )
        let resolved = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == intType)
    }
}

@Suite
struct OverloadedGenericCallExpectedTypeTests {
    @Test
    func returnedLambdaImplicitItUsesOverloadedCallExpectedResult() throws {
        let ctx = try semaContext(
            from: """
        fun <R> generic(block: () -> R): R = block()
        fun <T, R> T.generic(block: T.() -> R): R = block()
        fun <R> single(block: () -> R): R = block()
        class Box<T>(val value: T) {
            fun <R> mapLike(block: (T) -> R): R = block(value)
        }
        val runFoo: ((String) -> String) = run { { it } }
        val foo: ((String) -> String) = generic { { it } }
        val noOverload: ((String) -> String) = single { { it } }
        val explicitInner: ((String) -> String) = generic { { value: String -> value } }
        val explicitResult: ((String) -> String) = generic<(String) -> String> { { it } }
        fun memberMap(box: Box<String>): String = box.mapLike { it }
        fun safeMemberMap(box: Box<String>?): String = box?.mapLike { it } ?: ""
        fun runBox(): String = runFoo("OK")
        fun box(): String = foo("OK")
        """,
            includeStdlib: true
        )
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the inner lambda's implicit `it` to infer as String, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func genuinelyAmbiguousOverloadRemainsRejected() throws {
        let ctx = try semaContext(
            from: """
        fun <R> ambiguous(block: () -> R, marker: String): R = block()
        fun <R> ambiguous(block: () -> R, marker: Int): R = block()
        val result: String = ambiguous({ "OK" }, TODO())
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)],
            includeStdlib: true
        )
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" },
            "Expected incompatible overloads to remain ambiguous, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func uninferableGenericOverloadLosesToNonGenericCandidate() throws {
        // KUU-4466: `fun <T> kc(appDeclaration: Decl? = null)` declares `T`
        // but never mentions it, so `T` cannot be inferred from the call.
        // kotlinc drops the candidate and picks the non-generic overload
        // (koin `koinConfiguration { }` vs `koinConfiguration(declaration)`).
        let ctx = try semaContext(
            from: """
        typealias Decl = () -> Unit
        fun kc(declaration: Decl): String = "nongeneric"
        fun <T : Any> kc(appDeclaration: Decl? = null): Int = 2
        fun test(): Any = kc { }
        """,
            includeStdlib: false
        )
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the non-generic overload to win, got: \(ctx.diagnostics.diagnostics)"
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callIDs = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "kc"
            else { return nil }
            return id
        }
        let callID = try #require(callIDs.first)
        let callType = try #require(sema.bindings.exprType(for: callID))
        #expect(
            sema.types.displayName(of: callType, symbols: sema.symbols, interner: ctx.interner) == "String",
            "Expected the non-generic `kc` (String) to be chosen"
        )
    }

    @Test
    func soleUninferableGenericOverloadReportsInferDiagnostic() throws {
        // kotlinc rejects `baz { }` with "cannot infer type for type
        // parameter 'T'" even though `T` is unused; kswiftc now reports the
        // same SEMA-INFER instead of silently binding the phantom parameter.
        let ctx = try semaContext(
            from: """
        fun <T : Any> baz(d: (() -> Unit)? = null): Int = 2
        fun test(): Int = baz { }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)],
            includeStdlib: false
        )
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" },
            "Expected SEMA-INFER for the uninferable type parameter, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func extensionReceiverTypeParameterSuppliesNestedCallExpectedType() throws {
        // KUU-4199: `cont.resume(closed(closeCause))` on
        // `CancellableContinuation<in T>` — the extension's own type
        // parameter sits at a contravariant receiver-argument position, so
        // the receiver pins it to `ChannelResult<E>` and the nested generic
        // factory can infer its result-only variable. The member
        // `resume(value, onCancellation)` overload is arity-inapplicable and
        // must not block the extension candidate.
        let ctx = try semaContext(
            from: """
        class ChannelResult<out T> {
            companion object {
                fun <E> closed(cause: Throwable?): ChannelResult<E> = ChannelResult()
                fun <E> success(value: E): ChannelResult<E> = ChannelResult()
            }
        }
        interface CancellableContinuation<in T> {
            fun resume(value: T, onCancellation: ((cause: Throwable) -> Unit)?)
        }
        fun <T> CancellableContinuation<T>.resume(
            value: T,
            onCancellation: ((cause: Throwable) -> Unit)? = null
        ) {}
        class Chan<E> {
            fun resumeClosed(cont: CancellableContinuation<ChannelResult<E>>, cause: Throwable?) {
                cont.resume(ChannelResult.closed(cause))
            }
            fun resumeSuccess(cont: CancellableContinuation<ChannelResult<E>>, element: E) {
                cont.resume(ChannelResult.success(element))
            }
        }
        """,
            includeStdlib: false
        )
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the nested `closed` call to infer through the extension receiver, got: \(ctx.diagnostics.diagnostics)"
        )
    }
}
#endif
