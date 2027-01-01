#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct OverloadResolverTests {
    func makeEnv() -> (resolver: OverloadResolver, types: TypeSystem, symbols: SymbolTable, interner: StringInterner, ctx: SemaModule) {
        let setup = makeSemaModule()
        return (OverloadResolver(), setup.types, setup.symbols, setup.interner, setup.ctx)
    }

    @Test func testResolveCallReturnsNoViableDiagnosticAfterAllCandidateFilters() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let call = CallExpr(
            range: makeRange(start: 10, end: 20),
            calleeName: interner.intern("foo"),
            args: [CallArg(type: intType)]
        )

        var candidates: [SymbolID] = [SymbolID(rawValue: 999)]

        let notCallable = defineSymbol(
            kind: .property,
            name: "foo",
            suffix: "property",
            symbols: symbols,
            interner: interner
        )
        candidates.append(notCallable)

        let noSignature = defineSymbol(
            kind: .function,
            name: "foo",
            suffix: "noSignature",
            symbols: symbols,
            interner: interner
        )
        candidates.append(noSignature)

        // A zero-parameter signature rejects the call's argument count during
        // argument mapping, before any constraint diagnostics are produced.
        let wrongArity = defineCallable(
            kind: .function, name: "foo", suffix: "wrongArity",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(parameterTypes: [], returnType: intType)
        )
        candidates.append(wrongArity)

        // An extension function is inapplicable without an implicit receiver.
        let extensionWithoutReceiver = defineCallable(
            kind: .function, name: "foo", suffix: "extension",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(
                receiverType: types.stringType,
                parameterTypes: [intType],
                returnType: intType
            )
        )
        candidates.append(extensionWithoutReceiver)

        let resolved = resolver.resolveCall(
            candidates: candidates,
            call: call,
            expectedType: types.make(.primitive(.boolean, .nonNull)),
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.substitutedTypeArguments == [:])
        #expect(resolved.parameterMapping == [:])
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0002")
    }

    /// KUU-4141: a candidate whose concrete return type mismatches the
    /// expected type is not vetoed during resolution — the enclosing context
    /// performs the subtype check after the call resolves, so kotlinc-style
    /// position-specific diagnostics (initializer/return/argument) survive.
    @Test func testResolveCallKeepsConcreteReturnTypeMismatchForCallerCheck() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let fn = defineCallable(
            kind: .function, name: "foo", suffix: "concreteReturn",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(parameterTypes: [intType], returnType: intType)
        )

        let call = CallExpr(
            range: makeRange(start: 10, end: 20),
            calleeName: interner.intern("foo"),
            args: [CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [fn],
            call: call,
            expectedType: boolType,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == fn)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0])
    }

    @Test func testResolveCallReturnsAmbiguousDiagnosticForMultipleViableCandidates() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let call = CallExpr(
            range: makeRange(start: 30, end: 35),
            calleeName: interner.intern("foo"),
            args: [CallArg(type: intType)]
        )

        let first = defineCallable(
            kind: .function, name: "foo", suffix: "first",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(parameterTypes: [intType], returnType: intType)
        )

        let second = defineCallable(
            kind: .function, name: "foo", suffix: "second",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(parameterTypes: [intType], returnType: intType)
        )

        let resolved = resolver.resolveCall(
            candidates: [first, second],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0003")
    }

    @Test func testResolveCallReturnsChosenCandidateAndIdentityMapping() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))

        let constructor = defineCallable(
            kind: .constructor, name: "Ctor", suffix: "ctor",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(parameterTypes: [intType, boolType], returnType: boolType)
        )

        let call = CallExpr(
            range: makeRange(start: 40, end: 48),
            calleeName: interner.intern("Ctor"),
            args: [CallArg(type: intType), CallArg(type: boolType)]
        )

        let resolved = resolver.resolveCall(
            candidates: [constructor],
            call: call,
            expectedType: boolType,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == constructor)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0, 1: 1])
        #expect(resolved.substitutedTypeArguments == [:])
    }

    @Test func testResolveCallPrefersMostSpecificCandidate() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType

        let genericLike = defineCallable(
            kind: .function, name: "foo", suffix: "any",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(parameterTypes: [anyType], returnType: anyType)
        )

        let intSpecific = defineCallable(
            kind: .function, name: "foo", suffix: "int",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(parameterTypes: [intType], returnType: intType)
        )

        let call = CallExpr(
            range: makeRange(start: 50, end: 55),
            calleeName: interner.intern("foo"),
            args: [CallArg(type: intType)]
        )

        let resolved = resolver.resolveCall(
            candidates: [genericLike, intSpecific],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == intSpecific)
        #expect(resolved.diagnostic == nil)
    }

    @Test func testResolveCallInfersGenericTypeArgumentFromParameter() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let typeParamSymbol = defineSymbol(
            kind: .typeParameter,
            name: "T",
            suffix: "typeParam",
            symbols: symbols,
            interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(symbol: typeParamSymbol, nullability: .nonNull)))

        let generic = defineCallable(
            kind: .function, name: "id", suffix: "generic",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(
                parameterTypes: [typeParamType],
                returnType: typeParamType,
                typeParameterSymbols: [typeParamSymbol]
            )
        )

        let call = CallExpr(
            range: makeRange(start: 60, end: 63),
            calleeName: interner.intern("id"),
            args: [CallArg(type: intType)]
        )
        let resolved = resolver.resolveCall(
            candidates: [generic],
            call: call,
            expectedType: intType,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == generic)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments.count == 1)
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

    @Test func testResolveCallReturnsConstraintDiagnosticForGenericMismatch() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let typeParamSymbol = defineSymbol(
            kind: .typeParameter,
            name: "T",
            suffix: "constraint_typeParam",
            symbols: symbols,
            interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(symbol: typeParamSymbol, nullability: .nonNull)))

        let generic = defineCallable(
            kind: .function, name: "id", suffix: "constraint_generic",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(
                parameterTypes: [typeParamType],
                returnType: typeParamType,
                typeParameterSymbols: [typeParamSymbol]
            )
        )

        // An explicit type argument pins T = Boolean, so the Int argument
        // violates the instantiated parameter type and fails constraint
        // solving. (The expected type alone no longer vetoes: it is only an
        // inference hint — see testResolveCallKeepsConcreteReturnTypeMismatchForCallerCheck.)
        let call = CallExpr(
            range: makeRange(start: 64, end: 69),
            calleeName: interner.intern("id"),
            args: [CallArg(type: intType)],
            explicitTypeArgs: [boolType]
        )
        let resolved = resolver.resolveCall(
            candidates: [generic],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-TYPE-0001")
    }

    @Test func testResolveCallSkipsExtensionCandidateWithoutReceiver() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType

        let ext = defineCallable(
            kind: .function, name: "ext", suffix: "extension",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(
                receiverType: stringType,
                parameterTypes: [],
                returnType: intType
            )
        )

        let call = CallExpr(
            range: makeRange(start: 64, end: 68),
            calleeName: interner.intern("ext"),
            args: []
        )
        let resolved = resolver.resolveCall(
            candidates: [ext],
            call: call,
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0002")
    }

    @Test func testResolveCallAcceptsExtensionCandidateWithImplicitReceiver() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()

        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType

        let ext = defineCallable(
            kind: .function, name: "ext", suffix: "extension_with_receiver",
            symbols: symbols, interner: interner,
            signature: FunctionSignature(
                receiverType: stringType,
                parameterTypes: [],
                returnType: intType
            )
        )

        let call = CallExpr(
            range: makeRange(start: 68, end: 72),
            calleeName: interner.intern("ext"),
            args: []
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
    }

    private func defineCallable(
        kind: SymbolKind,
        name: String,
        suffix: String,
        symbols: SymbolTable,
        interner: StringInterner,
        signature: @autoclosure () -> FunctionSignature
    ) -> SymbolID {
        let symbol = defineSymbol(kind: kind, name: name, suffix: suffix, symbols: symbols, interner: interner)
        symbols.setFunctionSignature(signature(), for: symbol)
        return symbol
    }

    func defineSymbol(
        kind: SymbolKind,
        name: String,
        suffix: String,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID {
        symbols.define(
            kind: kind,
            name: interner.intern(name),
            fqName: [interner.intern("test"), interner.intern(suffix)],
            declSite: nil,
            visibility: .public,
            flags: []
        )
    }
}

extension OverloadResolverTests {
    @Test func testNaturalMatchKeepsSelectedSymbolAndInferredType() throws {
        let ctx = try semaContext(
            from: """
            fun <T> identity(value: T): T = value
            fun show(value: Long): Long = value
            fun show(value: Int): Int = value
            fun show(value: Any?): Any? = value
            fun use() = show(identity(5))
            """,
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let show = try #require(nameRefCallExprID(named: "show", in: ast, interner: ctx.interner))
        let identity = try #require(nameRefCallExprID(named: "identity", in: ast, interner: ctx.interner))
        let selected = try #require(sema.bindings.callBinding(for: show)?.chosenCallee)
        #expect(sema.symbols.functionSignature(for: selected)?.parameterTypes == [sema.types.intType])
        #expect(sema.bindings.exprType(for: show) == sema.types.intType)
        #expect(sema.bindings.callBinding(for: identity)?.substitutedTypeArguments == [sema.types.intType])
    }

    @Test func testEquivalentMembersPreferRealDeclarationAndPreserveImportedAmbiguity() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        types.symbolTable = symbols
        let name = interner.intern("choose")
        let callRange = makeRange(start: 100, end: 109)
        let syntheticRange = makeRange(start: 10, end: 15)
        let firstRange = makeRange(start: 20, end: 25)
        let secondRange = makeRange(start: 30, end: 35)

        func defineMember(_ ownerName: String, site: SourceRange, flags: SymbolFlags = []) -> SymbolID {
            let owner = interner.intern(ownerName)
            let ownerSymbol = symbols.define(kind: .object, name: owner, fqName: [owner], declSite: nil, visibility: .public)
            let member = symbols.define(
                kind: .function, name: name, fqName: [owner, name], declSite: site, visibility: .public, flags: flags
            )
            symbols.setParentSymbol(ownerSymbol, for: member)
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: [types.intType], returnType: types.stringType),
                for: member
            )
            return member
        }

        let synthetic = defineMember("Synthetic", site: syntheticRange, flags: .synthetic)
        let first = defineMember("First", site: firstRange)
        let second = defineMember("Second", site: secondRange)
        let candidates = [second, synthetic, first]
        let args = [CallArg(type: types.intType)]

        let inherited = resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(range: callRange, calleeName: name, args: args),
            expectedType: nil,
            ctx: ctx
        )
        #expect(inherited.chosenCallee == first)
        #expect(inherited.chosenCallee.flatMap { symbols.functionSignature(for: $0)?.returnType } == types.stringType)
        #expect(inherited.parameterMapping == [0: 0])
        #expect(inherited.diagnostic == nil)

        let imported = resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(
                range: callRange, calleeName: name, args: args, boundObjectDispatchReceiverCandidates: [first, second]
            ),
            expectedType: nil,
            ctx: ctx
        )
        #expect(imported.chosenCallee == nil)
        #expect(imported.diagnostic?.code == "KSWIFTK-SEMA-0003")
        #expect(imported.diagnostic?.primaryRange == callRange)
        #expect(imported.diagnostic?.secondaryRanges == [syntheticRange, firstRange, secondRange])
    }
}
#endif
