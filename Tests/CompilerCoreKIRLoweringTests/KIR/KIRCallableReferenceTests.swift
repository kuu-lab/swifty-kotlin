@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ReifiedCallableReferenceHOFAdapterTests {
    @Test
    func markedTypedThunkDecodesReceiverAndTwoTokens() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [fixture.types.stringType], returnType: fixture.types.stringType
        )))
        let reference = appendTypedExpr(
            .callableRef(receiver: nil, member: fixture.interner.intern("label"), range: makeRange()),
            type: functionType, fixture: fixture
        )
        fixture.bindings.markCollectionHOFLambdaExpr(reference)
        let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["typedReifiedThunk"])
        let callable = fixture.kirArena.appendExpr(.symbolRef(target), type: functionType)
        // Receiver plus two tokens must occupy distinct slots in the environment.
        let captures = [
            fixture.kirArena.appendExpr(.intLiteral(101), type: fixture.types.anyType),
            fixture.kirArena.appendExpr(.intLiteral(202), type: fixture.types.intType),
            fixture.kirArena.appendExpr(.intLiteral(303), type: fixture.types.intType),
        ]
        let result = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
        _ = fixture.kirArena.appendDecl(.function(KIRFunction(
            symbol: target, name: fixture.interner.intern("typedReifiedThunk"),
            params: [fixture.types.anyType, fixture.types.intType, fixture.types.intType, fixture.types.stringType].map {
                KIRParameter(symbol: fixture.driver.ctx.allocateSyntheticGeneratedSymbol(), type: $0)
            }, returnType: fixture.types.stringType,
            body: [.beginBlock, .call(callee: fixture.interner.intern("throwingTarget"),
                                     arguments: [], result: result, canThrow: true),
                   .returnValue(result), .endBlock], isSuspend: false, isInline: false
        )))
        fixture.driver.ctx.registerCallableValue(
            callable, symbol: target, callee: fixture.interner.intern("typedReifiedThunk"),
            captureArguments: captures, hasClosureParam: false
        )
        var instructions: [KIRInstruction] = []
        let arguments = fixture.driver.callLowerer.addCollectionHOFClosureArguments(
            loweredArgIDs: [callable], argExprIDs: [reference], sema: fixture.sema,
            arena: fixture.kirArena, interner: fixture.interner, instructions: &instructions
        )
        #expect(arguments.count == 2)
        let adapted = try #require(fixture.driver.ctx.callableValueInfo(for: arguments[0]))
        #expect(adapted.hasClosureParam)
        #expect(adapted.symbol != target)
        #expect(adapted.captureArguments == captures)
        let functions = fixture.driver.ctx.drainGeneratedCallableDecls().compactMap { id -> KIRFunction? in
            guard case let .function(function)? = fixture.kirArena.decl(id) else { return nil }
            return function
        }
        let adapter = try #require(functions.first { $0.symbol == adapted.symbol })
        #expect(adapter.params.count == 2) // closureRaw + logical String argument
        let loads = adapter.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, args, _, _, _, _, _) = instruction,
                  fixture.interner.resolve(callee) == "kk_array_get_inbounds" else { return nil }
            return args
        }
        #expect(loads.count == 3)
        let offsets = loads.compactMap { arguments -> Int64? in
            guard arguments.count == 2, case let .intLiteral(offset)? = fixture.kirArena.expr(arguments[1]) else { return nil }
            return offset
        }
        #expect(offsets == [2, 3, 4])
        let targetCall = try #require(adapter.body.first { instruction in
            if case let .call(symbol, _, _, _, _, _, _, _) = instruction { return symbol == target }
            return false
        })
        if case let .call(_, _, arguments, _, canThrow, _, _, _) = targetCall {
            #expect(arguments.count == 4) // decoded receiver + two tokens + logical argument
            #expect(Set(arguments.prefix(3)).count == 3)
            #expect(canThrow)
        }
    }
}

@Suite
struct ReifiedMemberDefaultLoweringTests {
    @Test
    func memberAndDefaultStubForwardMatchingTokenPairs() throws {
        let ctx = try kirContext(from: """
        enum class E { A, B }
        class Factory<C> {
            inline fun <reified T : Enum<T>> choice(noinline value: () -> Int = { 7 }): Array<T> = enumValues<T>()
            inline fun <reified A, reified B> ordered(value: Int = 0): String = A::class.simpleName + B::class.simpleName
            inline fun <reified T> String.extensionName(value: Int = 0): String = T::class.simpleName ?: "?"
        }
        fun direct(factory: Factory<String>) = factory.choice<E>({ 9 })
        fun defaults(factory: Factory<String>) = factory.choice<E>()
        fun orderedProbe(factory: Factory<String>) = factory.ordered<String, Int>()
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        for (name, leadingCount, tokenCount) in [("choice", 2, 2), ("ordered", 2, 4), ("extensionName", 3, 2)] {
            let member = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let signature = try #require(sema.symbols.functionSignature(for: member.symbol))
            #expect(signature.classTypeParameterCount == 1)
            let hiddenSymbols = signature.reifiedTypeParameterIndices.sorted().flatMap { index in
                let parameter = signature.typeParameterSymbols[index]
                return [SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter),
                        SyntheticSymbolScheme.reifiedKTypeSymbol(for: parameter)]
            }
            #expect(hiddenSymbols.count == tokenCount)
            #expect(member.params.count == leadingCount + tokenCount)
            #expect(Array(member.params.dropFirst(leadingCount)).map(\.symbol) == hiddenSymbols)
            #expect(member.params.dropFirst(leadingCount).allSatisfy { $0.type == sema.types.intType })
            let stub = try findKIRFunction(named: name + "$default", in: module, interner: ctx.interner)
            #expect(stub.params.count == member.params.count + 1)
            #expect(Array(stub.params.dropFirst(leadingCount).dropLast()).map(\.symbol) == hiddenSymbols)
            let forwarded = try #require(stub.body.compactMap { instruction -> [KIRExprID]? in
                if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                   symbol == member.symbol { return arguments }
                return nil
            }.first)
            #expect(forwarded.count == member.params.count)
            #expect(forwarded.dropFirst(leadingCount).map { module.arena.expr($0) } == hiddenSymbols.map { .symbolRef($0) })
        }

        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        for name in ["choice$default", "ordered$default", "extensionName$default", "direct", "defaults", "orderedProbe"] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let callees = extractCallees(from: function.body, interner: ctx.interner)
            #expect(!callees.contains("choice"))
            #expect(!callees.contains("ordered"))
            #expect(!callees.contains("extensionName"))
        }
    }
}

@Suite
struct ExtensionFunctionLabelTests {
    @Test
    func extensionReceiverLabelRemainsTypedAcrossBlockReturn() throws {
        let source = """
        class Scope(val value: Int)
        fun Scope.readLabel(): Int {
            val direct = this@readLabel.value
            return direct
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
    }

    @Test(arguments: [false, true])
    func qualifiedExtensionReceiverIsCapturedBySuspendReceiverLambda(fullyLowered: Bool) throws {
        let ctx = makeContextFromSource("""
        interface CC
        interface CScope { val ctx: CC }
        class Job

        fun CScope.reader(coroutineContext: CC) {
            val direct = this@reader.ctx
            val job = launch2(coroutineContext) {
                val inner = this@reader.ctx
                val own = this.ctx
            }
        }
        fun CScope.launch2(context: CC, block: suspend CScope.() -> Unit): Job = TODO()
        """, includeStdlib: true)
        if fullyLowered {
            try runToLowering(ctx)
        } else {
            try runToKIR(ctx)
        }
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let readerSymbol = try #require(ctx.symbol("reader"))
        let reader = try #require(sema.symbols.symbol(readerSymbol))
        #expect(reader.kind == .function)
        let receiver = SyntheticSymbolScheme.receiverParameterSymbol(for: reader.id)
        let receiverType = try #require(sema.symbols.functionSignature(for: reader.id)?.receiverType)
        let qualifiedRefs = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .thisRef(label?, _) = expr,
                  label == reader.name else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(qualifiedRefs.count == 2)
        for ref in qualifiedRefs {
            #expect(sema.bindings.identifierSymbol(for: ref) == receiver)
            #expect(sema.bindings.exprType(for: ref) == receiverType)
        }
        let lambda = try #require(ast.arena.exprs.enumerated().first { _, expr in
            if case let .lambdaLiteral(_, _, label?, _) = expr {
                return label == ctx.interner.intern("launch2")
            }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambda.offset))
        #expect(sema.bindings.captureSymbolsByExpr[lambdaID]?.contains(receiver) == true)
        let ownReceiver = SyntheticSymbolScheme.lambdaReceiverSymbol(for: lambdaID)
        let unqualifiedRefs = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .thisRef(nil, range) = expr,
                  range.start.file == reader.declSite?.start.file else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(unqualifiedRefs.count == 1)
        for ref in unqualifiedRefs {
            #expect(sema.bindings.identifierSymbol(for: ref) == ownReceiver)
        }
        _ = try #require(ctx.kir)
    }

    @Test func unknownExtensionReceiverLabelIsRejected() throws {
        let ctx = try semaContext(from: """
        class Scope
        fun Scope.reader() { val receiver = this@missing }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0053", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0053", in: ctx)
    }

    @Test
    func extensionReceiverLabelSmartCast() throws {
        let ctx = try semaContext(from: """
        sealed interface E<out A, out B>
        data class L<out A>(val value: A) : E<A, Nothing>
        fun <A, B> E<A, B>.g(p: (A) -> Boolean): Boolean =
            this@g is L<A> && p(value)
        fun <A, B> E<A, B>.h(): Int =
            if (this@h is L<*>) this@h.value.hashCode() else -1
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
    }

    @Test
    func memberFunctionNameLabelIsRejected() throws {
        let ctx = try semaContext(from: """
        class D {
            fun bar(): D = this@bar
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0053", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0053", in: ctx)
    }
}

@Suite
struct ExecutableEntryPointSelectorTests {
    @Test(arguments: [false, true])
    func firstFileLevelMainOrderIsPreserved(argsFirst: Bool) throws {
        let noargs = "fun main() {}"
        let args = "fun main(args: Array<String>) {}"
        let context = try kirContext(from: """
        package entrycontrols
        class Holder { fun main() {} }
        fun helper() { fun main() {} }
        \(argsFirst ? args : noargs)
        \(argsFirst ? noargs : args)
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!context.diagnostics.hasError)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let selected = try #require(kir.arena.function(for: symbol))
        #expect(sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve).joined(separator: ".") == "entrycontrols.main")
        #expect(selected.params.count == (argsFirst ? 1 : 0))
        let bridgeName = context.interner.intern("__kk_process_args_from_argv")
        #expect(sema.symbols.lookup(fqName: [bridgeName]) == nil)
    }

    @Test
    func exactDesignatedFunctionWinsAndMissingDoesNotFallback() throws {
        let context = try kirContext(from: """
        package entrycontrols
        fun main() {}
        fun launch(args: Array<String>) {}
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let launch = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: "entrycontrols.launch"
        ))
        #expect(sema.symbols.symbol(launch)?.fqName.map(context.interner.resolve).joined(separator: ".") == "entrycontrols.launch")
        #expect(kir.arena.function(for: launch)?.params.count == 1)
        #expect(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: "entrycontrols.missing"
        ) == nil)
    }

    @Test
    func scriptEntryPointWinsOverMainInAnotherFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mainPath = directory.appendingPathComponent("input0.kt").path
        let scriptPath = directory.appendingPathComponent("input1.kts").path
        let context = makeCompilationContext(
            inputs: [mainPath, scriptPath],
            moduleName: "ScriptEntrySelection",
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = context.sourceManager.addFile(path: mainPath, contents: Data("fun main() {}\n".utf8))
        _ = context.sourceManager.addFile(path: scriptPath, contents: Data("""
        var scriptValue = 1
        scriptValue += 1
        """.utf8))
        try runToKIR(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics.map(\.message))")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let selectedDecl = ast.sortedFiles.lazy.flatMap { $0.topLevelDecls }.first {
            sema.bindings.declSymbols[$0] == symbol
        }
        let declID = try #require(selectedDecl)
        guard case let .funDecl(funDecl)? = ast.arena.decl(declID) else {
            Issue.record("selected entry point is not a function declaration")
            return
        }
        #expect(funDecl.isScriptEntryPoint)
    }

    @Test
    func candidateWithoutKIRBodyIsSkipped() throws {
        let context = try kirContext(from: """
        fun main(value: Int) {}
        fun main(args: Array<String>) {}
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let first = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let partialArena = KIRArena()
        for declaration in kir.arena.declarations {
            if case let .function(function) = declaration, function.symbol == first { continue }
            _ = partialArena.appendDecl(declaration)
        }
        let selected = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: partialArena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        #expect(selected != first)
        #expect(partialArena.function(for: selected) != nil)
    }

    @Test
    func unsupportedFirstMatchingFunctionIsNotSkipped() throws {
        let context = try kirContext(from: """
        fun main(value: Int) {}
        fun main(args: Array<String>) {}
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!context.diagnostics.hasError)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: context.interner,
            symbols: sema.symbols, entryPointFQName: nil
        ))
        let selected = try #require(kir.arena.function(for: symbol))
        #expect(selected.params.count == 1)
        #expect(selected.params.first?.type == sema.types.intType)
    }
}

struct KIRErasedBridgeChecksTests {
    private func typeParameter(
        _ name: String,
        sema: SemaModule,
        interner: StringInterner,
        nullable: Bool = false
    ) -> (symbol: SymbolID, type: TypeID) {
        let interned = interner.intern(name)
        let symbol = sema.symbols.define(
            kind: .typeParameter,
            name: interned,
            fqName: [interned],
            declSite: nil,
            visibility: .private
        )
        let type = sema.types.make(.typeParam(TypeParamType(
            symbol: symbol,
            nullability: nullable ? .nullable : .nonNull
        )))
        return (symbol, type)
    }

    @Test
    func nonNullTerminalRejectsNullAndBecomesCheckType() {
        let (sema, _, types, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([types.stringType], for: t.symbol)

        #expect(!kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == types.stringType)
    }

    @Test
    func nullableTerminalAcceptsNullAndHasNoCheckType() {
        let (sema, _, types, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([types.nullableAnyType], for: t.symbol)

        #expect(kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == nil)
    }

    @Test
    func nullableIntermediateOnlyStopsNullabilitySearch() {
        let (sema, _, types, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        let u = typeParameter("U", sema: sema, interner: interner, nullable: true)
        sema.symbols.setTypeParameterUpperBounds([u.type], for: t.symbol)
        sema.symbols.setTypeParameterUpperBounds([types.stringType], for: u.symbol)

        #expect(kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == types.stringType)
    }

    @Test
    func selfReferenceUsesMissingBoundDefaults() {
        let (sema, _, _, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([t.type], for: t.symbol)

        #expect(kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == nil)
    }

    @Test
    func castTargetUsesPrimitiveNullabilityThroughChainedBounds() {
        let (sema, _, types, interner) = makeSemaModule()
        let dispatch = typeParameter("Dispatch", sema: sema, interner: interner)
        let outer = typeParameter("Outer", sema: sema, interner: interner)
        let inner = typeParameter("Inner", sema: sema, interner: interner, nullable: true)
        sema.symbols.setTypeParameterUpperBounds([inner.type], for: outer.symbol)
        sema.symbols.setTypeParameterUpperBounds([types.intType], for: inner.symbol)

        let cast = kirErasedDispatchArgumentCastTarget(
            implementationType: outer.type, dispatchType: dispatch.type, sema: sema
        )
        #expect(cast == types.makeNullable(types.intType))

        let definitelyNonNull = types.definitelyNonNullForm(of: outer.type)
        let nonNullCast = kirErasedDispatchArgumentCastTarget(
            implementationType: definitelyNonNull, dispatchType: dispatch.type, sema: sema
        )
        #expect(nonNullCast == types.intType)
    }

    @Test
    func castTargetUsesErasedDispatchSubtypeAndKeepsReferencesNullable() {
        let (sema, _, types, interner) = makeSemaModule()
        let dispatch = typeParameter("Dispatch", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([types.stringType], for: dispatch.symbol)

        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType, dispatchType: dispatch.type, sema: sema
        ) == nil)

        sema.symbols.setTypeParameterUpperBounds([dispatch.type], for: dispatch.symbol)
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType, dispatchType: dispatch.type, sema: sema
        ) == types.makeNullable(types.stringType))
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: dispatch.type, dispatchType: dispatch.type, sema: sema
        ) == nil)
    }

    @Test
    func castTargetAllowsConcreteDispatchOnlyWhenRequested() {
        let (sema, _, types, _) = makeSemaModule()
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType, dispatchType: types.nullableAnyType, sema: sema
        ) == nil)
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType,
            dispatchType: types.nullableAnyType,
            sema: sema,
            allowNonTypeParameterDispatchType: true
        ) == types.makeNullable(types.stringType))
    }
}

@Suite
struct WorkerExecuteAfterClosureAdapterTests {
    @Test(arguments: [false, true], [false, true])
    func forwardedOperationUsesRuntimeFunctionAndEnvironment(
        includeReceiverInSourceArguments: Bool, reversedNamedArguments: Bool
    ) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.unitType,
            isSuspend: false, nullability: .nonNull
        )))
        let range = makeRange()
        let receiverSource = appendTypedExpr(.nameRef(fixture.interner.intern("worker"), range),
            type: fixture.types.anyType, fixture: fixture)
        let delaySource = appendTypedExpr(.intLiteral(1, range),
            type: fixture.types.longType, fixture: fixture)
        let operationSource = appendTypedExpr(.nameRef(fixture.interner.intern("operation"), range),
            type: functionType, fixture: fixture)
        let receiver = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let delay = fixture.kirArena.appendTemporary(type: fixture.types.longType)
        let operation = fixture.kirArena.appendTemporary(type: functionType)
        let bridge = defineSemanticSymbol(in: fixture, kind: .function,
            fqName: ["kotlin", "native", "concurrent", "__kkWorkerExecuteAfter"])
        fixture.symbols.setExternalLinkName("kk_worker_execute_after", for: bridge)
        let delayArg = CallArgument(label: reversedNamedArguments ? fixture.interner.intern("afterMicroseconds") : nil,
            expr: delaySource)
        let operationArg = CallArgument(label: reversedNamedArguments ? fixture.interner.intern("operation") : nil,
            expr: operationSource)
        let originalArgs = (includeReceiverInSourceArguments ? [CallArgument(expr: receiverSource)] : [])
            + (reversedNamedArguments ? [operationArg, delayArg] : [delayArg, operationArg])
        let offset = includeReceiverInSourceArguments ? 1 : 0
        let binding = CallBinding(chosenCallee: bridge, substitutedTypeArguments: [],
            parameterMapping: reversedNamedArguments ? [offset: 1, offset + 1: 0] : [offset: 0, offset + 1: 1])
        #expect(fixture.driver.callLowerer.workerExecuteAfterOperationExpr(
            sourceArgExprs: originalArgs.map(\.expr), callBinding: binding
        ) == operationSource)
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            [receiver, delay, operation], originalArgs: originalArgs,
            callBinding: binding, chosenCallee: bridge, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &instructions
        )
        try #require(expanded.count == 4)
        #expect(expanded.prefix(2).elementsEqual([receiver, delay]))
        let calls = kirCalls(in: instructions)
        try #require(calls.count == 2)
        #expect(calls.map(\.arguments) == [[operation], [operation]])
        #expect(calls.map(\.callee) == [
            fixture.interner.intern("kk_function_value_fn_ptr"),
            fixture.interner.intern("kk_function_value_closure_raw"),
        ])
        #expect(calls[0].result == expanded[2])
        #expect(calls[1].result == expanded[3])
        #expect(calls.allSatisfy { !$0.canThrow && $0.thrownResult == nil })
    }
}

@Suite
struct FutureInvokeClosureAdapterTests {
    @Test(arguments: [false, true])
    func callbackExpandsToFunctionAndEnvironment(knownCallable: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [fixture.types.anyType], returnType: fixture.types.anyType,
            isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(.nameRef(fixture.interner.intern("code"), makeRange()),
            type: functionType, fixture: fixture)
        let valueSource = appendTypedExpr(.intLiteral(42, makeRange()),
            type: fixture.types.anyType, fixture: fixture)
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let value = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let environment = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let function = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["test", "callback"])
        if knownCallable {
            fixture.driver.ctx.registerCallableValue(callable, symbol: function,
                callee: fixture.interner.intern("callback"), captureArguments: [environment], hasClosureParam: true)
        }
        let bridge = defineSemanticSymbol(in: fixture, kind: .function,
            fqName: ["kotlin", "native", "concurrent", "__kkFutureInvoke"])
        fixture.symbols.setExternalLinkName("kk_future_invoke", for: bridge)
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            [callable, value], originalArgs: [CallArgument(expr: source), CallArgument(expr: valueSource)],
            chosenCallee: bridge, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &instructions
        )
        #expect(expanded.count == 3)
        #expect(expanded.last == value)
        if knownCallable {
            #expect(fixture.kirArena.expr(expanded[0]) == .symbolRef(function))
            #expect(expanded[1] == environment)
        } else {
            #expect(expanded[1] == callable)
            guard case let .symbolRef(adapterSymbol)? = fixture.kirArena.expr(expanded[0]) else {
                Issue.record("Expected a forwarded callback adapter")
                return
            }
            let adapter = try #require(fixture.kirArena.function(for: adapterSymbol))
            #expect(adapter.params.count == 2)
            let invoke = try #require(kirCalls(in: adapter.body).first)
            #expect(invoke.arguments.count == 2)
            #expect(invoke.canThrow)
            let thrown = try #require(invoke.thrownResult)
            #expect(adapter.body.contains(.rethrow(value: thrown)))
        }
    }

    @Test
    func ordinaryHomonymDoesNotExpand() {
        let fixture = makeKIRDirectLoweringFixture()
        let source = appendTypedExpr(.intLiteral(0, makeRange()), type: fixture.types.anyType, fixture: fixture)
        let arguments = (0..<2).map { _ in fixture.kirArena.appendTemporary(type: fixture.types.anyType) }
        let function = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["user", "__kkFutureInvoke"])
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.appendClosureArgumentsIfNeeded(
            arguments, originalArgs: [CallArgument(expr: source), CallArgument(expr: source)],
            chosenCallee: function, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &instructions
        )
        #expect(expanded == arguments)
        #expect(instructions.isEmpty)
    }
}
