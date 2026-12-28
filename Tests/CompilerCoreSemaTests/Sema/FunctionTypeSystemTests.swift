@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension TypeSystemTests {
    @Test
    func samSubtypePreservesProjectionBindingsAndCompleteSignatureEligibility() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        let ownerName = interner.intern("Mapper")
        let owner = symbols.define(
            kind: .interface, name: ownerName, fqName: [ownerName],
            declSite: nil, visibility: .public, flags: .funInterface
        )
        func child(_ name: String, kind: SymbolKind, flags: SymbolFlags = []) -> SymbolID {
            let id = interner.intern(name)
            let symbol = symbols.define(
                kind: kind, name: id, fqName: [ownerName, id],
                declSite: nil, visibility: .public, flags: flags
            )
            symbols.setParentSymbol(owner, for: symbol)
            return symbol
        }
        let parameter = child("T", kind: .typeParameter)
        let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter)))
        types.setNominalTypeParameterSymbols([parameter], for: owner)
        let method = child("map", kind: .function, flags: .abstractType)
        let signature = FunctionSignature(parameterTypes: [parameterType, types.intType], returnType: parameterType)
        symbols.setFunctionSignature(signature, for: method)
        let concrete = child("concrete", kind: .function)
        symbols.setFunctionSignature(signature, for: concrete)
        _ = child("property", kind: .property, flags: .abstractType)
        let incomplete = child("incomplete", kind: .function, flags: .abstractType)

        func nominal(_ arg: TypeArg) -> TypeID {
            types.make(.classType(ClassType(classSymbol: owner, args: [arg])))
        }
        func target(_ params: [TypeID], _ result: TypeID, isSuspend: Bool = false) -> TypeID {
            types.make(.functionType(FunctionType(params: params, returnType: result, isSuspend: isSuspend)))
        }
        let expected = target([types.stringType, types.intType], types.stringType)
        let broadReturn = target([types.stringType, types.intType], types.anyType)
        let readableArgs: [TypeArg] = [.invariant(types.stringType), .out(types.stringType)]
        for arg in readableArgs {
            #expect(types.isSubtype(nominal(arg), expected))
            #expect(!types.isSubtype(nominal(arg), target([types.intType, types.intType], types.stringType)))
            #expect(!types.isSubtype(nominal(arg), target([types.stringType, types.stringType], types.stringType)))
            #expect(!types.isSubtype(nominal(arg), target([types.stringType, types.intType], types.intType)))
            #expect(!types.isSubtype(nominal(arg), target([types.stringType], types.stringType)))
            #expect(!types.isSubtype(nominal(arg), target([types.stringType, types.intType], types.stringType, isSuspend: true)))
        }
        let erasedArgs: [TypeArg] = [.in(types.stringType), .star]
        for arg in erasedArgs {
            #expect(types.isSubtype(nominal(arg), broadReturn))
            #expect(!types.isSubtype(nominal(arg), expected))
        }

        // An abstract member with no signature was skipped above; making
        // its signature available creates a second eligible candidate.
        symbols.setFunctionSignature(signature, for: incomplete)
        #expect(!types.isSubtype(nominal(.invariant(types.stringType)), expected))
    }

    @Test
    func functionLUBJoinsCallableReferenceReturnTypes() {
        let types = TypeSystem()
        let stringType = types.stringType
        let intType = types.intType
        let booleanType = types.booleanType
        let intReference = types.make(.functionType(FunctionType(
            params: [stringType],
            returnType: intType,
            isCallableReference: true
        )))
        let booleanReference = types.make(.functionType(FunctionType(
            params: [stringType],
            returnType: booleanType,
            isCallableReference: true
        )))
        let expected = types.make(.functionType(FunctionType(
            params: [stringType],
            returnType: types.anyType,
            isCallableReference: false
        )))

        #expect(types.lub([intReference, booleanReference]) == expected)
        #expect(types.lub([booleanReference, intReference]) == expected)
        #expect(types.isSubtype(intReference, expected))
        #expect(types.isSubtype(booleanReference, expected))
    }

    @Test
    func functionLUBPreservesAnExistingDominatingCallableReferenceType() {
        let types = TypeSystem()
        let narrowReference = types.make(.functionType(FunctionType(
            params: [types.stringType],
            returnType: types.intType,
            isCallableReference: true
        )))
        let dominatingReference = types.make(.functionType(FunctionType(
            params: [types.stringType],
            returnType: types.anyType,
            isCallableReference: true
        )))

        #expect(types.lub([narrowReference, dominatingReference]) == dominatingReference)
    }

    @Test
    func functionLUBNormalizesReceiverToLeadingParameter() {
        let types = TypeSystem()
        let receiverIntReference = types.make(.functionType(FunctionType(
            receiver: types.stringType,
            params: [],
            returnType: types.intType,
            isCallableReference: true
        )))
        let receiverBooleanReference = types.make(.functionType(FunctionType(
            receiver: types.stringType,
            params: [],
            returnType: types.booleanType,
            isCallableReference: true
        )))
        let expected = types.make(.functionType(FunctionType(
            params: [types.stringType],
            returnType: types.anyType,
            isCallableReference: false
        )))

        #expect(types.lub([receiverIntReference, receiverBooleanReference]) == expected)
        #expect(types.isSubtype(receiverIntReference, expected))
        #expect(types.isSubtype(receiverBooleanReference, expected))
    }

    @Test
    func nominalFunctionArityKeepsOrdinaryShapeAndSuspendConversionPrecedence() {
        let types = TypeSystem()
        let ordinary = SymbolID(rawValue: 70)
        let suspended = SymbolID(rawValue: 71)
        let shared = SymbolID(rawValue: 72)
        let duplicated = SymbolID(rawValue: 73)
        let unknown = SymbolID(rawValue: 74)
        types.functionNInterfaceSymbols = [0: ordinary, 2: shared, 3: duplicated, 4: duplicated]
        types.suspendFunctionNInterfaceSymbols = [0: suspended, 1: shared]

        func nominal(_ symbol: SymbolID, _ arguments: [TypeID]) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, args: arguments.map { .invariant($0) })))
        }
        #expect(types.nominalFunctionType(for: nominal(ordinary, [types.unitType])) == FunctionType(
            params: [], returnType: types.unitType
        ))
        #expect(types.nominalFunctionType(for: nominal(suspended, [types.unitType])) == FunctionType(
            params: [], returnType: types.unitType, isSuspend: true
        ))

        // Synthetic overlapping registrations preserve the two existing
        // callers' different priorities rather than merging the catalogs.
        #expect(types.nominalFunctionInterfaceShape(of: shared)?.arity == 2)
        #expect(types.nominalFunctionInterfaceShape(of: shared)?.isSuspend == false)
        #expect(types.nominalFunctionType(for: nominal(shared, [types.intType, types.unitType])) == FunctionType(
            params: [types.intType], returnType: types.unitType, isSuspend: true
        ))
        #expect(types.nominalFunctionType(for: nominal(shared, [types.intType, types.intType, types.unitType])) == nil)

        let firstDuplicate = types.functionNInterfaceSymbols.first { $0.value == duplicated }?.key
        #expect(firstDuplicate != nil)
        #expect(types.nominalFunctionInterfaceShape(of: duplicated)?.arity == firstDuplicate)
        #expect(types.nominalFunctionInterfaceShape(of: unknown) == nil)
        #expect(types.nominalFunctionType(for: nominal(unknown, [types.unitType])) == nil)
    }

    @Test
    func functionLUBUsesGreatestLowerBoundForInputs() {
        let types = TypeSystem()
        let broadInput = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.intType
        )))
        let narrowInput = types.make(.functionType(FunctionType(
            params: [types.stringType],
            returnType: types.booleanType
        )))
        let expected = types.make(.functionType(FunctionType(
            params: [types.stringType],
            returnType: types.anyType
        )))

        #expect(types.lub([broadInput, narrowInput]) == expected)
        #expect(types.lub([narrowInput, broadInput]) == expected)
        #expect(types.isSubtype(broadInput, expected))
        #expect(types.isSubtype(narrowInput, expected))
    }

    @Test
    func functionLUBRetainsIncompatibleInputConstraints() {
        let types = TypeSystem()
        let stringInput = types.make(.functionType(FunctionType(
            params: [types.stringType],
            returnType: types.intType
        )))
        let intInput = types.make(.functionType(FunctionType(
            params: [types.intType],
            returnType: types.booleanType
        )))
        let joined = types.lub([stringInput, intInput])
        guard case let .functionType(function) = types.kind(of: joined),
              let parameter = function.params.first,
              case let .intersection(parts) = types.kind(of: parameter)
        else {
            Issue.record("Incompatible inputs should keep their intersection constraint.")
            return
        }

        #expect(Set(parts) == Set([types.stringType, types.intType]))
        #expect(types.isSubtype(stringInput, joined))
        #expect(types.isSubtype(intInput, joined))
        #expect(!types.isSubtype(types.stringType, parameter))
        #expect(!types.isSubtype(types.intType, parameter))
    }

    @Test
    func functionLUBRecursivelyJoinsFunctionReturnTypes() {
        let types = TypeSystem()
        let intProducer = types.make(.functionType(FunctionType(params: [], returnType: types.intType)))
        let booleanProducer = types.make(.functionType(FunctionType(params: [], returnType: types.booleanType)))
        let left = types.make(.functionType(FunctionType(params: [types.stringType], returnType: intProducer)))
        let right = types.make(.functionType(FunctionType(params: [types.stringType], returnType: booleanProducer)))
        let expectedProducer = types.make(.functionType(FunctionType(params: [], returnType: types.anyType)))
        let expected = types.make(.functionType(FunctionType(params: [types.stringType], returnType: expectedProducer)))

        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
    }

    @Test
    func functionLUBDoesNotJoinDifferentAritiesOrSuspendShapes() {
        let types = TypeSystem()
        let zeroArgument = types.make(.functionType(FunctionType(params: [], returnType: types.intType)))
        let oneArgument = types.make(.functionType(FunctionType(params: [types.stringType], returnType: types.booleanType)))
        let suspend = types.make(.functionType(FunctionType(params: [], returnType: types.booleanType, isSuspend: true)))

        #expect(types.lub([zeroArgument, oneArgument]) == types.anyType)
        #expect(types.lub([zeroArgument, suspend]) == types.anyType)
    }
}

extension TypeSystemTests {
    @Test(arguments: [false, true])
    func testFunctionReceiverMatchesLeadingParameter(isSuspend: Bool) {
        let types = TypeSystem()
        let int = types.make(.primitive(.int, .nonNull))
        let extensionType = types.make(.functionType(FunctionType(
            receiver: types.stringType, params: [int], returnType: int,
            isSuspend: isSuspend
        )))
        let ordinaryType = types.make(.functionType(FunctionType(
            params: [types.stringType, int], returnType: int,
            isSuspend: isSuspend
        )))
        #expect(types.isSubtype(extensionType, ordinaryType))
        #expect(types.isSubtype(ordinaryType, extensionType))

        let widerReceiver = types.make(.functionType(FunctionType(
            params: [types.anyType, int], returnType: int,
            isSuspend: isSuspend
        )))
        #expect(types.isSubtype(widerReceiver, extensionType))
        #expect(!types.isSubtype(extensionType, widerReceiver))

        let wrongReceiver = types.make(.functionType(FunctionType(
            params: [int, int], returnType: int, isSuspend: isSuspend
        )))
        #expect(!types.isSubtype(wrongReceiver, extensionType))
        let wrongSuspend = types.make(.functionType(FunctionType(
            params: [types.stringType, int], returnType: int,
            isSuspend: !isSuspend
        )))
        #expect(!types.isSubtype(wrongSuspend, extensionType))
        #expect(!types.isSubtype(types.makeNullable(ordinaryType), extensionType))
        #expect(types.isSubtype(ordinaryType, types.makeNullable(extensionType)))
    }

    @Test
    func testInheritedFunctionWitnessAndSuspendConversionCountAllInputSlots() {
        let types = TypeSystem()
        let functionInterface = SymbolID(rawValue: 80)
        let implementation = SymbolID(rawValue: 81)
        types.functionNInterfaceSymbols[3] = functionInterface
        types.setNominalDirectSupertypes([functionInterface], for: implementation)
        types.setNominalSupertypeTypeArgs([
            .invariant(types.intType), .invariant(types.stringType),
            .invariant(types.booleanType), .invariant(types.unitType),
        ], for: implementation, supertype: functionInterface)
        let nominal = types.make(.classType(ClassType(classSymbol: implementation)))
        let structural = types.make(.functionType(FunctionType(
            params: [types.intType, types.stringType, types.booleanType], returnType: types.unitType
        )))
        let targetShape = FunctionType(
            contextReceivers: [types.intType], receiver: types.stringType,
            params: [types.booleanType], returnType: types.unitType
        )
        let target = types.make(.functionType(targetShape))
        #expect(targetShape.inputCount == 3)
        #expect(types.functionTypeWitness(from: structural, compatibleWith: target) == structural)
        #expect(types.functionTypeWitness(from: nominal, compatibleWith: target) == structural)

        let suspendTarget = types.make(.functionType(FunctionType(
            contextReceivers: [types.intType], receiver: types.stringType,
            params: [types.booleanType], returnType: types.unitType, isSuspend: true
        )))
        #expect(types.suspendConversionSourceFunctionType(from: nominal, to: suspendTarget) == structural)
        #expect(types.suspendConversionType(from: nominal, to: suspendTarget) == types.make(.functionType(FunctionType(
            params: [types.intType, types.stringType, types.booleanType], returnType: types.unitType, isSuspend: true
        ))))
        let tooFewInputs = types.make(.functionType(FunctionType(
            contextReceivers: [types.intType], receiver: types.stringType,
            params: [], returnType: types.unitType
        )))
        #expect(types.functionTypeWitness(from: nominal, compatibleWith: tooFewInputs) == nil)
    }

    @Test
    func testFunctionReceiverCompatibilityFoldsContextReceivers() {
        let types = TypeSystem()
        let int = types.make(.primitive(.int, .nonNull))
        let extensionType = types.make(.functionType(FunctionType(
            contextReceivers: [int], receiver: types.stringType,
            params: [], returnType: int, isSuspend: true
        )))
        let ordinaryType = types.make(.functionType(FunctionType(
            contextReceivers: [int], params: [types.stringType],
            returnType: int, isSuspend: true
        )))
        // Since KUU-3175 context receivers and a receiver fold into leading
        // function parameters, `context(Int) String.() -> Int` has the same
        // effective shape as `(Int, String) -> Int`.
        let noContext = types.make(.functionType(FunctionType(
            params: [int, types.stringType], returnType: int, isSuspend: true
        )))
        #expect(types.isSubtype(extensionType, ordinaryType))
        #expect(types.isSubtype(ordinaryType, extensionType))
        // kotlinc folds context receivers and a receiver into the leading
        // function-parameter list: `context(Int) String.() -> Int`,
        // `context(Int) (String) -> Int`, and `(Int, String) -> Int` share
        // the `(Int, String) -> Int` shape and are mutual subtypes
        // (verified against kotlinc 2.4.20; KUU-3175, KUU-4061).
        #expect(types.isSubtype(extensionType, noContext))
        #expect(types.isSubtype(noContext, extensionType))

        // A mismatched parameter order is a different shape: the fold is
        // positional, so `(String, Int) -> Int` is not interchangeable.
        let mismatchedOrder = types.make(.functionType(FunctionType(
            params: [types.stringType, int], returnType: int, isSuspend: true
        )))
        #expect(!types.isSubtype(extensionType, mismatchedOrder))
        #expect(!types.isSubtype(mismatchedOrder, extensionType))

        // Folding must not drop the context slot: a plain type missing the
        // leading Int parameter has a different arity and must not match.
        let missingContextSlot = types.make(.functionType(FunctionType(
            params: [types.stringType], returnType: int, isSuspend: true
        )))
        #expect(!types.isSubtype(extensionType, missingContextSlot))
        #expect(!types.isSubtype(missingContextSlot, extensionType))

        // The folded context slot is a normal contravariant parameter
        // position: `context(Any)` accepts where `context(Int)` is expected.
        let widerContext = types.make(.functionType(FunctionType(
            contextReceivers: [types.anyType], receiver: types.stringType,
            params: [], returnType: int, isSuspend: true
        )))
        #expect(types.isSubtype(widerContext, extensionType))
        #expect(!types.isSubtype(extensionType, widerContext))
    }
}

@Suite
struct UnitCoercionGenericCallInferenceTests {
    @Test
    func unitUpperBoundOutputVariableCoercesLambdaBody() throws {
        let source = """
        fun <U : Unit> fork(task: () -> U) {}
        fun <T> infer(task: () -> T) {}
        fun test() {
            fork { 42 }
            infer { 42 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let forkCall = try call(named: "fork", path: ctx.inputPath(), in: ctx)
        let inferCall = try call(named: "infer", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.callBinding(for: forkCall)?.substitutedTypeArguments == [sema.types.unitType])
        #expect(sema.bindings.callBinding(for: inferCall)?.substitutedTypeArguments == [sema.types.intType])
    }

    @Test
    func discardedGenericCallUsesItsEffectiveUpperBound() throws {
        let source = """
        fun <K> materialize(): K = "str" as K
        fun consume(block: () -> Unit) {}
        fun run() {
            consume { materialize() }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let callExpr = try call(named: "materialize", path: ctx.inputPath(), in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: callExpr))
        #expect(binding.substitutedTypeArguments == [sema.types.nullableAnyType])
    }

    @Test
    func discardedGenericCallKeepsTypeInferredFromNonLambdaArgument() throws {
        let source = """
        fun <T> choose(seed: T, block: () -> T): T = block()
        fun consume(block: () -> Unit) {}
        fun run() {
            consume { choose(42) { 7 } }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let chooseCall = try call(named: "choose", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.callBinding(for: chooseCall)?.substitutedTypeArguments == [sema.types.intType])
    }

    @Test
    func discardedCharSequenceMinOfWithKeepsComparatorType() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        fun consume(block: () -> Unit) {}
        fun run(empty: CharSequence) {
            consume { empty.minOfWith(Comparator<Int> { a, b -> a.compareTo(b) }) { it.code } }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
            let ctx = makeCompilationContext(
                inputs: [path], includeStdlib: true, stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let callExpr = try call(named: "minOfWith", path: path, in: ctx)
            #expect(sema.bindings.callBinding(for: callExpr)?.substitutedTypeArguments == [sema.types.intType])
        }
    }

    @Test
    func discardedCallDoesNotInventReifiedTypeArgument() throws {
        let ctx = try semaContext(from: """
        inline fun <reified R : Any> R?.materialize(): R? = this
        inline fun <reified R : Any> String.unrelatedResult(): R? = null
        fun accept(block: () -> Unit) {}
        fun probe(value: String) {
            value.unrelatedResult()
            accept { value.unrelatedResult() }
            value.unrelatedResult<Int>()
            val contextual: Int? = value.unrelatedResult()
            value.materialize()
        }
        """, expecting: [.error("KSWIFTK-SEMA-INFER", count: 2)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-INFER", "KSWIFTK-SEMA-INFER"])
    }

    @Test
    func explicitAndFixedReturnCallsRemainAccepted() throws {
        let source = """
        fun <K> materialize(): K = "str" as K
        fun fixed(): String = "str"
        fun consume(block: () -> Unit) {}
        fun run() {
            consume { materialize<String>() }
            consume { fixed() }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func genericCallWithConsumedValueStillRequiresInferenceEvidence() throws {
        let source = """
        fun <K> materialize(): K = "str" as K
        fun consume(block: () -> Unit) {}
        fun run() {
            consume {
                val value = materialize()
            }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" },
                "Expected an inference diagnostic, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func discardedScopeCallCoercesItsGenericLambdaResultToUnit() throws {
        let source = """
        fun <T, R> T.let(block: (T) -> R): R = block(this)
        fun <T> myRun(action: () -> T): T = action()
        fun foo(): String = "foo"
        var result = "fail"
        fun <K> materialize(): K {
            result = "K"
            return "str" as K
        }
        fun test1(n: Int, b: Boolean) {
            n.let {
                if (b) return@let
                myRun {
                    result = "O"
                    foo()
                }
            }
        }
        fun test2(n: Int, b: Boolean) {
            n.let {
                if (b) return@let
                materialize()
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    private func call(named name: String, path: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { id, expr in
            let calleeName: InternedString?
            switch expr {
            case let .call(callee, _, _, _):
                guard case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
                calleeName = name
            case let .memberCall(_, name, _, _, _):
                calleeName = name
            default:
                return false
            }
            return calleeName.map(ctx.interner.resolve) == name
                && sema.bindings.callBinding(for: id) != nil
        }
        #expect(calls.count == 1)
        return try #require(calls.first)
    }
}

@Suite
struct ContravariantContinuationConstraintTests {
    @Test
    func testBundledCancellableStartAcceptsAnyNullableCompletion() throws {

        let calls = """
        @OptIn(InternalCoroutinesApi::class)
        internal fun <R> (suspend () -> R).ff() {
            this.startCoroutineCancellable(NO_CB)
            this.startCoroutineCancellable<R>(NO_CB)
        }
        @OptIn(InternalCoroutinesApi::class)
        fun <R> typed(block: suspend () -> R, completion: Continuation<Any?>) {
            block.startCoroutineCancellable(completion)
            block.startCoroutineCancellable<R>(completion)
        }
        fun <R> widened(completion: Continuation<Any?>): Continuation<R> = completion
        """
        // Separate packages keep the declaration-order/getter matrix independent
        // while compiling the bundled source stdlib only once per route.
        let configurations = [(false, false), (false, true), (true, false), (true, true)]
        let sources = configurations.enumerated().map { index, configuration in
            let (completionDeclaredFirst, useGetter) = configuration
            let completion = """
            private val NO_CB = object : Continuation<Any?> {
                override val context: CoroutineContext \(useGetter ? "get()" : "") = EmptyCoroutineContext
                override fun resumeWith(result: Result<Any?>) {}
            }
            """
            return """
            package sample\(index)
            import kotlin.coroutines.*
            import kotlinx.coroutines.InternalCoroutinesApi
            import kotlinx.coroutines.intrinsics.startCoroutineCancellable

            \(completionDeclaredFirst ? completion : calls)
            \(completionDeclaredFirst ? calls : completion)
            """
        }
        try withTemporaryFiles(contents: sources) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: true, stdlibLibraryPath: nil)
            try runSema(context)
            let errors = context.errorDiagnostics
            #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")
            let sema = try #require(context.sema)
            let callable = try #require(context.symbol("kotlinx.coroutines.intrinsics.startCoroutineCancellable"))
            #expect(sema.symbols.isSourceBackedSymbol(callable))
            #expect(sema.symbols.symbol(callable)?.flags.contains(.importedLibrary) == false)
        }
    }

    @Test
    func testBundledCancellableStartRejectsNarrowerCompletion() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        import kotlin.coroutines.*
        import kotlinx.coroutines.intrinsics.startCoroutineCancellable

        fun <R> generic(block: suspend () -> R, completion: Continuation<Int>) {
            block.startCoroutineCancellable(completion)
        }
        fun concrete(block: suspend () -> String, completion: Continuation<Int>) {
            block.startCoroutineCancellable<String>(completion)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
            let context = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(context)
            let errors = context.errorDiagnostics
            #expect(errors.count == 2, "\(errors.map { "\($0.code): \($0.message)" })")
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-TYPE-0001" })
        }
    }

    @Test
    func testElvisArgumentSeesReceiverSubstitutedParameterType() throws {
        TestStdlibCache.shared.prepare()
        // `Result.failure`'s type parameter appears only in its return type, so
        // the call needs the expected `Result<Unit>` propagated through the
        // `?.let { ... } ?: RESUME` elvis argument (Ktor's ByteChannel).
        let source = """
        import kotlin.coroutines.*

        class Task(private val continuation: Continuation<Unit>) {
            fun resume(throwable: Throwable?) {
                continuation.resumeWith(throwable?.let { Result.failure(it) } ?: RESUME)
            }

            companion object {
                val RESUME = Result.success(Unit)
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
            let context = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(context)
            let errors = context.errorDiagnostics
            #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")
        }
    }

    @Test
    func testForwardObjectCompletionRejectsNarrowerType() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        import kotlin.coroutines.*
        import kotlinx.coroutines.intrinsics.startCoroutineCancellable

        fun <R> generic(block: suspend () -> R) {
            block.startCoroutineCancellable(NARROW)
            block.startCoroutineCancellable<R>(NARROW)
        }
        fun concrete(block: suspend () -> String) {
            block.startCoroutineCancellable(NARROW)
            block.startCoroutineCancellable<String>(NARROW)
        }
        private val NARROW = object : Continuation<Int> {
            override val context: CoroutineContext get() = EmptyCoroutineContext
            override fun resumeWith(result: Result<Int>) {}
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
            let context = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(context)
            let errors = context.errorDiagnostics
            #expect(errors.count == 4, "\(errors.map { "\($0.code): \($0.message)" })")
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-TYPE-0001" })
        }
    }
}
