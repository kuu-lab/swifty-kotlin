@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JavaPlatformNullReturnAdjustmentTests {
    @Test
    func returnAdjustmentsClassifyNullableShapes() {
        let parameter = TypeKind.typeParam(TypeParamType(symbol: SymbolID(rawValue: 1), nullability: .nullable))
        let cases: [(TypeKind, Bool, LeanParser.JavaPlatformNullReturnAdjustment)] = [
            (parameter, true, .makePlatform),
            (parameter, false, .keep),
            (.stringStruct(.nullable), false, .makePlatform),
            (.any(.nullable), false, .makePlatform),
            (.primitive(.int, .nullable), false, .keep),
            (.classType(ClassType(classSymbol: SymbolID(rawValue: 2), nullability: .nullable)), false, .makePlatformWithArguments),
        ]
        for (kind, isClassParameter, expected) in cases {
            #expect(LeanParser.javaPlatformNullReturnAdjustment(
                kind: kind, nullable: true, isClassParameter: isClassParameter
            ) == expected)
            #expect(LeanParser.javaPlatformNullReturnAdjustment(
                kind: kind, nullable: false, isClassParameter: isClassParameter
            ) == .keep)
            #expect(LeanParser.javaPlatformNullArgumentAdjustment(kind: kind) == (kind == parameter))
        }
    }

    @Test
    func concurrentUpdatesAndMappingRespectDeclaredValueNullability() throws {
        let context = try semaContext(
            from: """
            import java.util.concurrent.ConcurrentHashMap
            import java.util.concurrent.ConcurrentMap
            fun required(map: ConcurrentHashMap<String, String>): String = map.computeIfAbsent("key") { "value" }
            fun allowed(map: ConcurrentHashMap<String, String?>): String? = map.computeIfAbsent("key") { null }
            fun put(map: ConcurrentMap<String, String>): String = map.putIfAbsent("key", "value")
            fun replace(map: ConcurrentMap<String, String>): String = map.replace("key", "value")
            fun concretePut(map: ConcurrentHashMap<String, String>): String = map.putIfAbsent("key", "value")
            fun concreteReplace(map: ConcurrentHashMap<String, String>): String = map.replace("key", "value")
            fun badMapping(map: ConcurrentHashMap<String, String>): String = map.computeIfAbsent("key") { null }
            fun badValue(map: ConcurrentHashMap<String, String?>): String = map.computeIfAbsent("key") { null }
            """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)],
            includeStdlib: true
        )
        let errors = context.errorDiagnostics
        let lines = errors.compactMap { diagnostic in
            diagnostic.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(lines.sorted() == Array(5...10), "\(errors)")
    }

    @Test(arguments: [SourceOrigin.user, .bundledStdlib])
    func unmarkedJavaUtilitiesRetainNullableReturns(origin: SourceOrigin) throws {
        let files = [
            "properties.kt": """
            package java.util
            class Properties {
                fun getProperty(key: String): String? = null
                fun setProperty(key: String, value: String): Any? = null
            }
            object Objects {
                fun toString(value: Any?, fallback: String?): String? = fallback
            }
            """,
            "matcher.kt": """
            package java.util.regex
            class Matcher { fun group(group: Int): String? = null }
            """,
            "concurrent.kt": """
            package java.util.concurrent
            class ConcurrentHashMap<K, V> {
                fun computeIfAbsent(key: K, mapping: (K) -> V): V? = null
            }
            """,
        ]
        let ctx = makeCompilationContext(inputs: files.keys.sorted(), includeStdlib: false)
        for path in files.keys.sorted() {
            let source = try #require(files[path])
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: origin)
        }
        try runSema(ctx)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        for member in [
            "Properties.getProperty", "Properties.setProperty", "Objects.toString",
            "regex.Matcher.group", "concurrent.ConcurrentHashMap.computeIfAbsent",
        ] {
            let symbol = try #require(ctx.symbol("java.util." + member))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(sema.types.nullability(of: signature.returnType) == .nullable, "\(member)")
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
