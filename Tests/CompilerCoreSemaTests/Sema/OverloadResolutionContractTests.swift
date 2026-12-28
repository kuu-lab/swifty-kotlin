@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OverloadCandidateBoundEvidenceTests {
    @Test(arguments: [false, true])
    func probeAndResolveReadDependentBoundsFromEitherRepresentation(storedOnly: Bool) throws {
        let ctx = makeContextFromSource("""
        interface Producer<out E>
        @Suppress("UNCHECKED_CAST", "KSWIFTK-SEMA-UNCHECKED-CAST")
        fun <T, M : Producer<T>> takeProjected(value: M): T = value as T
        """, includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let function = try #require(ctx.symbol("takeProjected"))
        let declared = try #require(symbols.functionSignature(for: function))
        let typeParameter = try #require(declared.typeParameterSymbols.first)
        let dependentParameter = try #require(declared.typeParameterSymbols.last)
        let bound = try #require(declared.typeParameterUpperBoundsList.last?.first)
        symbols.setTypeParameterUpperBounds(storedOnly ? [bound] : [], for: dependentParameter)
        let signature = FunctionSignature(
            parameterTypes: declared.parameterTypes,
            returnType: declared.returnType,
            valueParameterSymbols: declared.valueParameterSymbols,
            typeParameterSymbols: declared.typeParameterSymbols,
            typeParameterUpperBoundsList: storedOnly ? [] : declared.typeParameterUpperBoundsList
        )
        symbols.setFunctionSignature(signature, for: function)

        let owner = try #require(ctx.symbol("Producer"))
        let projected = sema.types.make(.classType(ClassType(
            classSymbol: owner, args: [.out(sema.types.stringType)], nullability: .nonNull
        )))
        let typeVariables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let resultVariable = try #require(typeVariables[typeParameter])
        let dependentVariable = try #require(typeVariables[dependentParameter])
        let resolver = OverloadResolver()
        let prechecked = resolver.probeArgumentTypeSubstitution(
            signature: signature, typeVarBySymbol: typeVariables,
            knownArgumentTypes: [0: projected], typeSystem: sema.types
        )
        #expect(prechecked[resultVariable] == sema.types.stringType)
        #expect(prechecked[dependentVariable] == projected)

        let resolved = resolver.resolveCall(
            candidates: [function],
            call: CallExpr(range: makeRange(start: 0, end: 1), calleeName: ctx.interner.intern("takeProjected"),
                           args: [CallArg(type: projected)]),
            expectedType: nil, ctx: sema
        )
        #expect(resolved.chosenCallee == function)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[resultVariable] == sema.types.stringType)
        #expect(resolved.substitutedTypeArguments[dependentVariable] == projected)
    }
    @Test
    func integerLiteralUsesOnlyOneDistinctPrimitiveUpperBound() throws {
        let (sema, _, _, interner) = makeSemaModule()
        let symbols = sema.symbols
        let types = sema.types
        let name = interner.intern("literal")
        let function = symbols.define(
            kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public
        )
        let typeParameterName = interner.intern("T")
        let typeParameter = symbols.define(
            kind: .typeParameter, name: typeParameterName, fqName: [name, typeParameterName],
            declSite: nil, visibility: .private
        )
        let parameterType = types.make(.typeParam(TypeParamType(symbol: typeParameter)))
        let nullableByte = types.makeNullable(types.byteType)
        let cases: [([TypeID], Bool)] = [
            ([types.byteType], true),
            ([nullableByte, types.byteType, nullableByte], true),
            ([types.byteType, types.shortType, types.byteType], false),
            ([types.shortType, types.byteType, types.shortType], false),
        ]
        let variable = try #require(types.makeTypeVarBySymbol([typeParameter])[typeParameter])
        for (bounds, accepted) in cases {
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [parameterType], returnType: parameterType,
                typeParameterSymbols: [typeParameter], typeParameterUpperBoundsList: [bounds]
            ), for: function)
            let result = OverloadResolver().resolveCall(
                candidates: [function],
                call: CallExpr(range: makeRange(start: 0, end: 1), calleeName: name,
                               args: [CallArg(type: types.intType, signedIntegerLiteral: 1)]),
                expectedType: nil, ctx: sema
            )
            if accepted {
                #expect(result.chosenCallee == function)
                #expect(result.diagnostic == nil)
                #expect(result.substitutedTypeArguments[variable] == types.byteType)
            } else {
                #expect(result.chosenCallee == nil)
                #expect(result.diagnostic != nil)
            }
        }
    }
}

@Suite
struct OverloadRankingTests {
    @Test
    func resolvesVarargElementsAndExplicitContextArgumentTogether() {
        let (sema, _, _, interner) = makeSemaModule()
        let symbols = sema.symbols
        let types = sema.types
        let name = interner.intern("pick")
        let function = symbols.define(
            kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public
        )
        let valuesName = interner.intern("values")
        let values = symbols.define(
            kind: .valueParameter, name: valuesName, fqName: [name, valuesName],
            declSite: nil, visibility: .private
        )
        let scopeName = interner.intern("scope")
        let scope = symbols.define(
            kind: .valueParameter, name: scopeName, fqName: [name, scopeName],
            declSite: nil, visibility: .private
        )
        symbols.setFunctionSignature(FunctionSignature(
            contextParameterSymbols: [scope], contextParameterTypes: [types.stringType],
            parameterTypes: [types.intType], returnType: types.intType,
            valueParameterSymbols: [values], valueParameterIsVararg: [true]
        ), for: function)
        let resolved = OverloadResolver().resolveCall(
            candidates: [function],
            call: CallExpr(range: makeRange(start: 0, end: 1), calleeName: name, args: [
                CallArg(type: types.intType, signedIntegerLiteral: 1),
                CallArg(type: types.intType, signedIntegerLiteral: 2),
                CallArg(label: scopeName, type: types.stringType),
            ]),
            expectedType: nil, ctx: sema
        )
        #expect(resolved.chosenCallee == function)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.parameterMapping == [0: 0, 1: 0])
        #expect(resolved.contextParameterArgumentMapping == [2: 0])
    }

    @Test func receiverAndArgumentsMustAgreeOnSpecificity() throws {
        _ = try semaContext(from: """
        open class Parent
        class Child : Parent()
        fun Parent.rank(value: String): String = "parent"
        fun Child.rank(value: Any): String = "child"
        val result = Child().rank("value")
        """, expecting: [.error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution")])
    }

    @Test func varargCannotBreakATieBetweenUnrelatedExtensionReceivers() throws {
        _ = try semaContext(from: """
        interface First
        interface Second
        class Both : First, Second
        fun First.rank(vararg values: Int): Int = 1
        fun Second.rank(): Int = 2
        val result = Both().rank()
        """, expecting: [.error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution")])
    }

    @Test func ranksAnApplicableMemberBeforeEvenAMoreSpecificExtension() throws {
        _ = try semaContext(from: """
        class Target {
            fun choose(value: Any): Int = 1
            fun choose(value: Int, other: Int): Int = 1
        }
        fun Target.choose(value: String): String = "extension"
        fun Target.choose(value: String, other: String): String = "extension"

        fun checkMember(): Int {
            val result = Target().choose("value")
            return result
        }
        fun checkExtension(): String {
            val result = Target().choose("value", "other")
            return result
        }
        """)
    }

    @Test func ranksNearestReceiverAndSupportsReceiverLambda() throws {
        _ = try semaContext(from: """
        open class Base
        open class Middle : Base()
        class Leaf : Middle() { fun id(): Int = 1 }
        fun Base.choose(block: Leaf.() -> Int): Boolean = false
        fun Middle.choose(block: Leaf.() -> Int): String = "middle"
        fun Leaf.choose(block: Leaf.() -> Int): Int = block(this)
        fun check(): Int {
            val result = Leaf().choose { id() }
            return result
        }
        """)
    }

    @Test func ranksDirectFunctionOverSamForReorderedNamedArguments() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(): Int }
        fun choose(number: Int, operation: () -> Int): Int = operation()
        fun choose(operation: Action, number: Int): String = "sam"
        fun check(): Int {
            val result = choose(operation = { 2 }, number = 1)
            return result
        }
        """)
    }

    @Test func narrowerReceiverCanSelectEquivalentSamOverload() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(): Int }
        open class Base
        class Leaf : Base()
        fun Base.choose(block: () -> Int): String = "base"
        fun Leaf.choose(block: Action): Int = 2
        fun check(): Int {
            val result = Leaf().choose { 42 }
            return result
        }
        """)
    }

    @Test func comparesOmittedDefaultsRatherThanDeclarationLengthForVarargs() throws {
        _ = try semaContext(from: """
        fun choose(vararg values: Int, flag: Boolean = false): String = "default"
        fun choose(first: Int, second: Int, vararg tail: Int): Int = 2
        fun check(): Int {
            val result = choose(1, 2)
            return result
        }
        """)
    }

    @Test func ranksNonVarargAndFewerOmittedDefaults() throws {
        _ = try semaContext(from: """
        fun rank(value: Int): Int = value
        fun rank(vararg value: Int): String = "vararg"
        fun select(value: Int = 1): Int = value
        fun select(value: Int = 1, other: String = ""): String = other
        fun check(): Int {
            val fixed = rank(3)
            val defaulted = select()
            return fixed + defaulted
        }
        """)
    }
}

@Suite
struct SelectedCallResolutionContractTests {
    private static let declarations = """
    class Receiver {
        fun choose(prefix: String, value: Int): Int = value
    }

    fun <T> Receiver.choose(prefix: T, value: String): T = prefix
    @Suppress("UNCHECKED_CAST", "KSWIFTK-SEMA-UNCHECKED-CAST")
    fun <T : String> payload(): T = "nested" as T
    """

    @Test(arguments: [false, true])
    func successfulExtensionKeepsItsReceiverArgumentsAndNestedBinding(implicit: Bool) throws {
        // The explicit member-expression lane additionally exercises contextual
        // inference of the nested call; the implicit lane gives it a type argument.
        let caller = implicit
            ? """
              fun Receiver.probe(): String = choose(value = payload<String>(), prefix = "prefix")
              """
            : """
              fun probe(receiver: Receiver): String = receiver.choose(value = payload(), prefix = "prefix")
              """
        let ctx = makeContextFromSource(Self.declarations + "\n" + caller, includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try callNamed("choose", in: ctx)
        let bound = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(bound.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: bound.chosenCallee))
        let receiver = try #require(ctx.symbol("Receiver"))

        #expect(selected.fqName == [ctx.interner.intern("choose")])
        #expect(signature.receiverType == sema.types.make(.classType(ClassType(classSymbol: receiver, args: [], nullability: .nonNull))))
        #expect(bound.parameterMapping == [0: 1, 1: 0])
        #expect(bound.substitutedTypeArguments == [sema.types.stringType])
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)

        let nestedCall = try callNamed("payload", in: ctx)
        let nested = try #require(sema.bindings.callBinding(for: nestedCall))
        #expect(nested.chosenCallee == ctx.symbol("payload"))
        #expect(nested.substitutedTypeArguments == [sema.types.stringType])
        #expect(sema.bindings.exprType(for: nestedCall) == sema.types.stringType)
    }

    @Test
    func replacingArgumentTypesPreservesLambdaLiteralSyntax() {
        let types = TypeSystem()
        let interner = StringInterner()
        let lambdaType = types.make(.functionType(FunctionType(
            params: [], returnType: types.stringType
        )))
        let updatedLambdaType = types.make(.functionType(FunctionType(
            params: [], returnType: types.anyType
        )))
        let call = CallExpr(
            range: makeRange(start: 0, end: 1),
            calleeName: interner.intern("choose"),
            args: [
                CallArg(type: lambdaType, isLambdaLiteral: true),
                CallArg(type: lambdaType, isLambdaLiteral: true),
                CallArg(type: types.intType),
            ]
        )
        let replaced = call.replacingArgumentTypes([0: updatedLambdaType, 2: types.longType])
        #expect(replaced.args.map(\.type) == [updatedLambdaType, lambdaType, types.longType])
        #expect(replaced.args.map(\.isLambdaLiteral) == [true, true, false])

        let unchanged = call.replacingArgumentTypes([:])
        #expect(unchanged.args.map(\.type) == [lambdaType, lambdaType, types.intType])
        #expect(unchanged.args.map(\.isLambdaLiteral) == [true, true, false])
    }

    @Test
    func probingDoesNotCommitRejectedDiagnosticsOrCandidateState() throws {
        let ctx = makeContextFromSource(Self.declarations, includeStdlib: false)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let receiver = try #require(ctx.symbol("Receiver"))
        let member = try #require(ctx.symbol("Receiver.choose"))
        let extensionFunction = try #require(ctx.symbol("choose"))
        let receiverType = sema.types.make(.classType(ClassType(classSymbol: receiver, args: [], nullability: .nonNull)))
        let call = CallExpr(
            range: makeRange(start: 0, end: 1),
            calleeName: ctx.interner.intern("choose"),
            args: ["value", "prefix"].map {
                CallArg(label: ctx.interner.intern($0), type: sema.types.stringType)
            }
        )
        let candidates = [member, extensionFunction]
        let resolver = OverloadResolver()
        let probe = resolver.probeCall(
            candidates: candidates, call: call, expectedType: nil,
            implicitReceiverType: receiverType, ctx: sema
        )
        #expect(probe.viableCandidates.map(\.symbol) == [extensionFunction])
        #expect(probe.failureDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0473"])
        #expect(ctx.diagnostics.diagnostics.isEmpty)

        let selected = resolver.resolveCall(
            candidates: candidates, call: call, expectedType: nil,
            implicitReceiverType: receiverType, ctx: sema
        )
        #expect(selected.chosenCallee == extensionFunction)
        #expect(selected.parameterMapping == [0: 1, 1: 0])
        #expect(Array(selected.substitutedTypeArguments.values) == [sema.types.stringType])
        #expect(selected.diagnostic == nil)
    }

    @Test
    func namedArgumentOrderDoesNotCreateAFalseNaturalOverloadWinner() {
        let (sema, _, _, interner) = makeSemaModule()
        let symbols = sema.symbols
        let types = sema.types
        let name = interner.intern("choose")
        let x = interner.intern("x")
        let y = interner.intern("y")

        func defineCandidate(_ discriminator: String, labels: [InternedString], parameterTypes: [TypeID]) -> SymbolID {
            let path = [interner.intern(discriminator), name]
            let function = symbols.define(
                kind: .function, name: name, fqName: path, declSite: nil, visibility: .public
            )
            let parameters = labels.map { label in
                symbols.define(
                    kind: .valueParameter, name: label, fqName: path + [label],
                    declSite: nil, visibility: .private
                )
            }
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: parameterTypes, returnType: types.unitType,
                valueParameterSymbols: parameters, valueParameterIsVararg: [false, false]
            ), for: function)
            return function
        }

        let first = defineCandidate("first", labels: [x, y], parameterTypes: [types.intType, types.stringType])
        let second = defineCandidate("second", labels: [y, x], parameterTypes: [types.stringType, types.intType])
        let call = CallExpr(
            range: makeRange(start: 0, end: 1), calleeName: name,
            args: [CallArg(label: x, type: types.intType), CallArg(label: y, type: types.stringType)]
        )
        let resolver = OverloadResolver()
        let identity = resolver.resolveCall(candidates: [first], call: call, expectedType: nil, ctx: sema)
        let reversed = resolver.resolveCall(candidates: [second], call: call, expectedType: nil, ctx: sema)
        #expect(identity.chosenCallee == first)
        #expect(identity.diagnostic == nil)
        #expect(identity.parameterMapping == [0: 0, 1: 1])
        #expect(reversed.chosenCallee == second)
        #expect(reversed.diagnostic == nil)
        #expect(reversed.parameterMapping == [0: 1, 1: 0])

        for candidates in [[first, second], [second, first]] {
            let resolved = resolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: sema)
            #expect(resolved.chosenCallee == nil)
            #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0003")
        }
    }

    @Test
    func noApplicableCandidateKeepsOnlyTheFinalDiagnostic() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun probe(receiver: Receiver): String = receiver.choose(value = true, prefix = "prefix")
        """, includeStdlib: false)
        try runSema(ctx)

        let sema = try #require(ctx.sema)
        let call = try callNamed("choose", in: ctx)
        #expect(sema.bindings.callBinding(for: call) == nil)
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473"])
        #expect(errors.first?.primaryRange == ctx.ast?.arena.exprRange(call))
    }

    private func callNamed(_ name: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, member, _, _, _):
                return ctx.interner.resolve(member) == name
            case let .call(callee, _, _, _):
                guard case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == name
            default:
                return false
            }
        }
        #expect(calls.count == 1)
        return try #require(calls.first)
    }
}
