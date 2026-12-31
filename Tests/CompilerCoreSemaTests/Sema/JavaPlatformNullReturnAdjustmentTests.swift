@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JavaPlatformNullReturnAdjustmentTests {
    @Test
    func adjustsSupportedReturnKinds() {
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        let classParameter = SymbolID(rawValue: 1)
        let memberParameter = SymbolID(rawValue: 2)
        let cases: [(TypeKind, Nullability)] = [
            (.typeParam(TypeParamType(symbol: classParameter, nullability: .nullable)), .platformType),
            (.typeParam(TypeParamType(symbol: memberParameter, nullability: .nullable)), .nullable),
            (.stringStruct(.nullable), .platformType),
            (.any(.nullable), .platformType),
            (.primitive(.int, .nullable), .nullable),
        ]

        for (kind, outcome) in cases {
            let original = types.make(kind)
            let actual = phase.javaPlatformNullReturnType(
                original,
                ownerFQName: ["java", "util", "concurrent", "ConcurrentHashMap"],
                memberName: "computeIfAbsent",
                classTypeParameterSymbols: [classParameter],
                types: types
            )
            #expect(actual == types.withNullability(outcome, for: original), "\(kind)")
        }
    }

    @Test
    func adjustsOnlyImmediateTypeParameterArgumentsOfNullableClasses() {
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        let parameter = SymbolID(rawValue: 1)
        let classSymbol = SymbolID(rawValue: 2)
        let capture = CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.nullableAnyType)
        let plain = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let nullableCapture = types.make(.typeParam(TypeParamType(
            symbol: parameter, nullability: .nullable, capture: capture
        )))
        let platformCapture = types.make(.typeParam(TypeParamType(
            symbol: parameter, nullability: .platformType, capture: capture
        )))
        let platform = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .platformType)))
        let nested = types.make(.classType(ClassType(classSymbol: SymbolID(rawValue: 3), args: [.invariant(plain)])))
        let inputArguments: [TypeArg] = [
            .invariant(plain), .in(nullableCapture), .out(plain), .star,
            .invariant(platform), .invariant(nested), .out(types.nullableAnyType),
        ]
        let expectedArguments: [TypeArg] = [
            .invariant(platform), .in(platformCapture), .out(platform), .star,
            .invariant(platform), .invariant(nested), .out(types.nullableAnyType),
        ]
        let enclosingArguments: [TypeArg] = [.invariant(plain)]

        for nullability in [Nullability.nullable, .nonNull, .platformType] {
            let original = types.make(.classType(ClassType(
                classSymbol: classSymbol,
                args: inputArguments,
                enclosingTypeArgs: enclosingArguments,
                nullability: nullability
            )))
            let expected = nullability == .nullable ? types.make(.classType(ClassType(
                classSymbol: classSymbol,
                args: expectedArguments,
                enclosingTypeArgs: enclosingArguments,
                nullability: .platformType
            ))) : original
            let actual = phase.javaPlatformNullReturnType(
                original,
                ownerFQName: ["java", "util", "concurrent", "ConcurrentHashMap"],
                memberName: "computeIfAbsent",
                classTypeParameterSymbols: [],
                types: types
            )
            #expect(actual == expected, "\(nullability)")
        }
    }

    @Test(arguments: [SourceOrigin.user, .bundledStdlib])
    func unmarkedNavigableAndSortedMembersRespectWrittenNullability(origin: SourceOrigin) throws {
        let path = "navigation.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        package java.util
        interface ReturnComparator<T>
        interface Entry<K, V>
        interface SortedMap<K, V> {
            fun comparator(): ReturnComparator<in K>?
        }
        interface SortedSet<E> {
            fun comparator(): ReturnComparator<in E>?
        }
        interface NavigableMap<K, V> {
            fun firstEntry(): Entry<K, V>?
            fun ceilingKey(key: K): K?
        }
        interface NavigableSet<E> {
            fun pollFirst(): E?
        }
        """.utf8), origin: origin)
        try runSema(ctx)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        for method in ["SortedMap.comparator", "SortedSet.comparator", "NavigableMap.firstEntry",
                       "NavigableMap.ceilingKey", "NavigableSet.pollFirst"] {
            let symbol = try #require(ctx.symbol("java.util." + method))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(sema.types.nullability(of: signature.returnType) == .nullable, "\(method)")
            if case let .classType(nominal) = sema.types.kind(of: signature.returnType) {
                for argument in nominal.args {
                    let type = try #require(argument.projectionComponents.type)
                    #expect(sema.types.nullability(of: type) == .nonNull)
                }
            }
        }
    }

    @Test(arguments: [SourceOrigin.user, .bundledStdlib])
    func unannotatedQueueMembersStayNullable(origin: SourceOrigin) throws {
        let path = "priority_queue.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        package java.util
        interface ReturnComparator<T>
        class PriorityQueue<E> {
            fun comparator(): ReturnComparator<in E>? = null
            fun peek(): E? = null
            fun poll(): E? = null
        }
        """.utf8), origin: origin)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("java.util.PriorityQueue"))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
        for name in ["peek", "poll", "comparator"] {
            let symbol = try #require(ctx.symbol("java.util.PriorityQueue." + name))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(sema.types.nullability(of: signature.returnType) == .nullable)
            if name == "comparator" {
                guard case let .classType(returnType) = sema.types.kind(of: signature.returnType) else {
                    Issue.record("Expected comparator return type")
                    return
                }
                let argument = sema.types.make(.typeParam(TypeParamType(symbol: parameter)))
                #expect(returnType.args == [.in(argument)])
            }
        }
    }
}

@Suite
struct PlatformConstraintInferenceTests {
    @Test(arguments: [Nullability.nonNull, .nullable, .platformType])
    func platformFunctionParameterInfersInputType(actualNullability: Nullability) {
        let result = resolve(actualNullability: actualNullability, expectedNullability: .platformType)
        #expect(result.resolved.chosenCallee == result.candidate)
        #expect(result.resolved.diagnostic == nil)
        #expect(result.resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == result.inputType)
    }

    @Test
    func platformFunctionValueInfersNonNullTargetInputType() {
        let result = resolve(actualNullability: .platformType, expectedNullability: .nonNull)
        #expect(result.resolved.chosenCallee == result.candidate)
        #expect(result.resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == result.inputType)
    }

    @Test
    func nullableFunctionValueStillRejectsNonNullTarget() {
        let result = resolve(actualNullability: .nullable, expectedNullability: .nonNull)
        #expect(result.resolved.chosenCallee == nil)
        #expect(result.resolved.diagnostic != nil)
    }

    @Test
    func platformFunctionParameterStillRejectsConcreteInputMismatch() {
        let result = resolve(actualNullability: .nonNull, expectedNullability: .platformType, mismatchedExplicitArgument: true)
        #expect(result.resolved.chosenCallee == nil)
        #expect(result.resolved.diagnostic != nil)
    }

    @Test(arguments: [Nullability.nonNull, .nullable, .platformType])
    func platformNominalParameterInfersArgumentType(actualNullability: Nullability) {
        let result = resolveNominal(actualNullability: actualNullability, expectedNullability: .platformType)
        #expect(result.resolved.chosenCallee == result.candidate)
        #expect(result.resolved.diagnostic == nil)
        #expect(result.resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == result.inputType)
    }

    @Test
    func platformNominalResultInfersFromNonNullExpectedType() {
        let result = resolveNominal(actualNullability: .platformType, expectedNullability: .nonNull, inferFromResult: true)
        #expect(result.resolved.chosenCallee == result.candidate)
        #expect(result.resolved.substitutedTypeArguments[TypeVarID(rawValue: 0)] == result.inputType)
    }

    @Test
    func nullableNominalValueStillRejectsNonNullTarget() {
        let result = resolveNominal(actualNullability: .nullable, expectedNullability: .nonNull)
        #expect(result.resolved.chosenCallee == nil)
        #expect(result.resolved.diagnostic != nil)
    }

    @Test
    func platformNominalParameterStillRejectsExplicitMismatch() {
        let result = resolveNominal(actualNullability: .nonNull, expectedNullability: .platformType, mismatchedExplicitArgument: true)
        #expect(result.resolved.chosenCallee == nil)
        #expect(result.resolved.diagnostic != nil)
    }

    private func resolve(
        actualNullability: Nullability,
        expectedNullability: Nullability,
        mismatchedExplicitArgument: Bool = false
    ) -> (resolved: ResolvedCall, candidate: SymbolID, inputType: TypeID) {
        let setup = makeSemaModule()
        let types = setup.types
        let symbols = setup.symbols
        let interner = setup.interner
        let parameter = symbols.define(kind: .typeParameter, name: interner.intern("T"), fqName: [interner.intern("T")], declSite: nil, visibility: .public)
        let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let candidate = symbols.define(kind: .function, name: interner.intern("extract"), fqName: [interner.intern("extract")], declSite: nil, visibility: .public)
        let expectedFunction = types.make(.functionType(FunctionType(
            params: [parameterType], returnType: types.intType, nullability: expectedNullability
        )))
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [expectedFunction], returnType: parameterType, typeParameterSymbols: [parameter]
        ), for: candidate)
        let inputType = types.stringType
        let actualFunction = types.make(.functionType(FunctionType(
            params: [inputType], returnType: types.intType, nullability: actualNullability
        )))
        let call = CallExpr(
            range: makeRange(start: 1, end: 5), calleeName: interner.intern("extract"),
            args: [CallArg(type: actualFunction)], explicitTypeArgs: mismatchedExplicitArgument ? [types.intType] : []
        )
        let resolved = OverloadResolver().resolveCall(candidates: [candidate], call: call, expectedType: nil, ctx: setup.ctx)
        return (resolved, candidate, inputType)
    }
    private func resolveNominal(
        actualNullability: Nullability,
        expectedNullability: Nullability,
        inferFromResult: Bool = false,
        mismatchedExplicitArgument: Bool = false
    ) -> (resolved: ResolvedCall, candidate: SymbolID, inputType: TypeID) {
        let setup = makeSemaModule()
        let types = setup.types
        let symbols = setup.symbols
        let interner = setup.interner
        let parameter = symbols.define(kind: .typeParameter, name: interner.intern("T"), fqName: [interner.intern("T")], declSite: nil, visibility: .public)
        let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let box = symbols.define(kind: .class, name: interner.intern("Box"), fqName: [interner.intern("Box")], declSite: nil, visibility: .public)
        func boxed(_ argument: TypeID, _ nullability: Nullability) -> TypeID {
            types.make(.classType(ClassType(classSymbol: box, args: [.invariant(argument)], nullability: nullability)))
        }
        let candidate = symbols.define(kind: .function, name: interner.intern("extract"), fqName: [interner.intern("extract")], declSite: nil, visibility: .public)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: inferFromResult ? [] : [boxed(parameterType, expectedNullability)],
            returnType: inferFromResult ? boxed(parameterType, actualNullability) : parameterType,
            typeParameterSymbols: [parameter]
        ), for: candidate)
        let inputType = types.stringType
        let call = CallExpr(
            range: makeRange(start: 1, end: 5), calleeName: interner.intern("extract"),
            args: inferFromResult ? [] : [CallArg(type: boxed(inputType, actualNullability))],
            explicitTypeArgs: mismatchedExplicitArgument ? [types.intType] : []
        )
        let resolved = OverloadResolver().resolveCall(
            candidates: [candidate], call: call,
            expectedType: inferFromResult ? boxed(inputType, expectedNullability) : nil, ctx: setup.ctx
        )
        return (resolved, candidate, inputType)
    }
}
