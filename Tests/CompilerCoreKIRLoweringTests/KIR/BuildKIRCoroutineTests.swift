@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func boundCallableReferenceToSuspendInlineLongExtensionBuildsKIR() throws {
        let source = """
        import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
        import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn
        import kotlin.coroutines.resume

        suspend inline fun Long.longArgs(a: Long, b: Long, c: Long) =
            suspendCoroutineUninterceptedOrReturn<Long> {
                it.resume(this + a + b + c)
                COROUTINE_SUSPENDED
            }

        suspend fun main(): Long {
            val ref = 1L::longArgs
            return ref(1L, 1L, 1L)
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors: \(errors)")
        let module = try #require(ctx.kir)
        let main = try findKIRFunction(named: "main", in: module, interner: ctx.interner)
        #expect(main.isSuspend)
    }

    @Test
    func suspendReceiverFunctionValueForwardedThroughHelperPreservesEnvironment() throws {
        let source = """
        import kotlinx.coroutines.*
        fun runValue(block: suspend CoroutineScope.() -> Int): Int = runBlocking(block = block)
        fun main() {
            val bonus = 7
            val block: suspend CoroutineScope.() -> Int = { bonus + 23 }
            println(runValue(block))
        }
        """
        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { $0.function }

        let helper = try #require(functions.first { $0.name == ctx.interner.intern("runValue") })
        #expect(!extractCallees(from: helper.body, interner: ctx.interner)
            .contains(where: { runtimeFunctionCreateCallees().contains($0) }))
        let launcherCall = try #require(helper.body.first { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == ctx.interner.intern("runBlocking$default")
        })
        guard case let .call(_, _, arguments, _, _, _, _, _) = launcherCall else { return }
        #expect(arguments.count == 3)
        #expect(module.arena.expr(arguments[0]) == .intLiteral(0))
        #expect(module.arena.expr(arguments[1]) == .symbolRef(helper.params[0].symbol))
        #expect(module.arena.expr(arguments[2]) == .intLiteral(1))
        #expect(try findKIRCoroutineBlockAdapters(in: ctx).isEmpty)

        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func suspendLambdaFunctionValueRetainsTypeAndDoesNotCallDelayDirectly() throws {
        let source = try diffCaseSource("suspend_lambda_delay_function_value.kt", file: #filePath)
        let ctx = try loweringContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let suspendCalls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == ctx.interner.intern("suspend")
        }
        #expect(suspendCalls.count == 3)
        for call in suspendCalls {
            let type = try #require(sema.bindings.exprType(for: call))
            guard case let .functionType(functionType) = sema.types.kind(of: type) else {
                Issue.record("Expected a suspend function value")
                continue
            }
            #expect(functionType.isSuspend)
            #expect(functionType.returnType == sema.types.intType)
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(sema.symbols.symbol(callee)?.fqName.map(ctx.interner.resolve) == ["kotlin", "suspend"])
            #expect(sema.symbols.functionSignature(for: callee)?.valueParameterAllowsNonLocalReturn == [false])
            guard case let .call(_, _, args, _) = ast.arena.expr(call) else { continue }
            let lambda = try #require(args.first?.expr)
            #expect(!sema.bindings.isCoroutineLauncherLambdaExpr(lambda))
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(lambda))
        }
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let delayCalls = functions.flatMap { function in
            function.body.compactMap { instruction -> (KIRFunction, KIRExprID)? in
                guard case let .call(_, _, arguments, result?, _, _, _, _) = instruction,
                      let duration = arguments.first,
                      let forwardedContinuation = arguments.last,
                      module.arena.expr(duration) == .longLiteral(10)
                          || module.arena.expr(duration) == .intLiteral(10),
                      function.body.contains(where: { candidate in
                          guard case let .returnIfEqual(lhs, _) = candidate else { return false }
                          return lhs == result
                      })
                else { return nil }
                return (function, forwardedContinuation)
            }
        }
        #expect(delayCalls.count == 2, "Both suspending fixture lambdas must forward a delay result")
        for (function, forwardedContinuation) in delayCalls {
            let continuation = try #require(function.params.last)
            let parameter = try #require(sema.symbols.symbol(continuation.symbol))
            #expect(!function.isSuspend)
            #expect(continuation.type == function.returnType)
            #expect(parameter.kind == .valueParameter)
            #expect(parameter.flags.contains(.synthetic))
            #expect(function.body.contains(.constValue(
                result: forwardedContinuation, value: .symbolRef(continuation.symbol)
            )) || resolveForwardedSymbolRef(forwardedContinuation, in: function.body, module: module)
                == continuation.symbol)
            #expect(sema.symbols.lookupAll(fqName: Array(parameter.fqName.dropLast()))
                .compactMap { sema.symbols.symbol($0) }
                .contains {
                    $0.kind == .function && $0.flags.contains(.synthetic)
                        && ($0.id == function.symbol || $0.name == function.name)
                })
        }
        #expect(!functions.contains { function in
            function.body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return callee == KnownCompilerNames(interner: ctx.interner).delay
            }
        })
    }

    @Test
    func coroutineLauncherFunctionValueAdapterPreservesCapturesAndReceiver() throws {
        let source = """
        import kotlinx.coroutines.*
        fun main() = runBlocking {
            val bonus = 7
            val block: suspend CoroutineScope.() -> Int = { bonus }
            println(async(block = block).await())
        }
        """
        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let lambdaFunctions = try findKIRLambdaFunctions(in: ctx)
        let launcherLambda = try #require(lambdaFunctions.first { function in
            guard let receiver = function.params.first?.symbol else { return false }
            return function.body.contains { instruction in
                guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                      let first = arguments.first, let last = arguments.last,
                      module.arena.expr(first) == .symbolRef(receiver)
                else { return false }
                return function.body.contains { producer in
                    guard case let .call(_, _, inputs, result, _, _, _, _) = producer,
                          result == last, let input = inputs.first
                    else { return false }
                    return (try? referencedKIRFunction(input, in: module))?.isSuspend == true
                }
            }
        })
        #expect(try findKIRCoroutineBlockAdapters(in: ctx).isEmpty)
        let calls = launcherLambda.body.compactMap { instruction -> (arguments: [KIRExprID], result: KIRExprID?)? in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction else { return nil }
            return (arguments, result)
        }
        let launcherReceiver = try #require(launcherLambda.params.first?.symbol)
        let launch = try #require(calls.first {
            guard let first = $0.arguments.first, let last = $0.arguments.last,
                  module.arena.expr(first) == .symbolRef(launcherReceiver) else { return false }
            return calls.contains { producer in
                producer.result == last
                    && producer.arguments.first.flatMap { try? referencedKIRFunction($0, in: module) }?.isSuspend == true
            }
        })
        let entry = try #require(calls.first { $0.result == launch.arguments.last }?.arguments.first)
        let adapter = try referencedKIRFunction(entry, in: module)
        #expect(adapter.isSuspend)
        #expect(adapter.params.count == 2)
        let captureLoad = try #require(adapter.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, args, result, _, _, _, _) = instruction,
                  args.count == 2,
                  case .intLiteral(2) = module.arena.expr(args[1])
            else { return nil }
            return result
        }.first)
        let invocation = try #require(adapter.body.first { instruction in
            guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
            return module.arena.declarations.contains {
                $0.function?.symbol == symbol && $0.function?.isSuspend == true
            }
        })
        guard case let .call(_, _, arguments, _, _, _, _, _) = invocation else { return }
        #expect(arguments.count == 2)
        #expect(adapter.body.contains { instruction in
            guard case let .call(_, _, args, result, _, _, _, _) = instruction else { return false }
            return result == arguments[0] && args.first == captureLoad
        })
        let receiverCastOperand = try #require(adapter.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, args, result, _, _, _, _) = instruction,
                  result == arguments[1]
            else { return nil }
            return args.first
        }.first)
        #expect(
            resolveForwardedSymbolRef(receiverCastOperand, in: adapter.body, module: module)
                == adapter.params[1].symbol
        )
    }

    @Test func testSuspendCoroutineUninterceptedOrReturnLoweringReturnsOnSuspendedToken() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let anyType = fixture.types.anyType

        let continuationSymbol = defineSemanticSymbol(
            in: fixture,
            kind: .interface,
            fqName: ["kotlin", "coroutines", "Continuation"]
        )
        let continuationType = fixture.types.make(.classType(ClassType(
            classSymbol: continuationSymbol,
            args: [.invariant(anyType)],
            nullability: .nonNull
        )))
        let blockType = fixture.types.make(.functionType(FunctionType(
            params: [continuationType],
            returnType: anyType,
            isSuspend: false,
            nullability: .nonNull
        )))

        let suspendedExpr = appendTypedExpr(
            .call(
                callee: appendTypedExpr(
                    .nameRef(fixture.interner.intern(runtimeCallee(.coroutineSuspended)), range),
                    type: anyType,
                    fixture: fixture
                ),
                typeArgs: [],
                args: [],
                range: range
            ),
            type: anyType,
            fixture: fixture
        )
        let lambdaBody = suspendedExpr
        let lambdaExpr = appendTypedExpr(
            .lambdaLiteral(
                params: [fixture.interner.intern("cont")],
                body: lambdaBody,
                range: range
            ),
            type: blockType,
            fixture: fixture
        )
        let calleeExpr = appendTypedExpr(
            .nameRef(KnownCompilerNames(interner: fixture.interner).suspendCoroutineUninterceptedOrReturn, range),
            type: anyType,
            fixture: fixture
        )
        let callExpr = appendTypedExpr(
            .call(
                callee: calleeExpr,
                typeArgs: [],
                args: [CallArgument(expr: lambdaExpr)],
                range: range
            ),
            type: anyType,
            fixture: fixture
        )

        fixture.bindings.markStdlibSpecialCallExpr(callExpr, kind: .suspendCoroutineUninterceptedOrReturn)

        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerCallExpr(
            callExpr,
            calleeExpr: calleeExpr,
            args: [CallArgument(expr: lambdaExpr)],
            ast: fixture.ast,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            propertyConstantInitializers: [:],
            instructions: &emit.instructions
        )

        #expect(emit.instructions.contains { instruction in
            if case .returnValue = instruction { return true }
            return false
        })
        #expect(emit.instructions.contains { instruction in
            if case .jumpIfEqual = instruction { return true }
            return false
        })
    }
}

extension BuildKIRRegressionTests {
    @Test(arguments: [0, 1, 4])
    func testStoredSuspendReceiverValueBoxesCaptureEnvironment(parameterCount: Int) throws {
        let parameters = Array(repeating: "Int", count: parameterCount).joined(separator: ", ")
        let names = (0..<parameterCount).map { "p\($0)" }.joined(separator: ", ")
        let ctx = try kirContext(from: """
        fun main() {
            val label = "v"
            val body: suspend String.(\(parameters)) -> Unit = {
                \(parameterCount == 0 ? "" : names + " ->")
                println("$label:$this")
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let main = try #require(functions.first { $0.name == KnownCompilerNames(interner: ctx.interner).main })
        let adapter = try #require(main.body.compactMap { instruction -> KIRFunction? in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  let entry = arguments.first,
                  case let .symbolRef(symbol) = module.arena.expr(entry),
                  let function = functions.first(where: { $0.symbol == symbol && $0.isSuspend })
            else { return nil }
            return function
        }.first)
        #expect(adapter.isSuspend)
        #expect(adapter.params.count == parameterCount + 2)
        let captureLoad = try #require(adapter.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, args, result, _, _, _, _) = instruction,
                  args.count == 2,
                  case .intLiteral(2) = module.arena.expr(args[1])
            else { return nil }
            return result
        }.first)
        let lambdaSymbols = Set(try findKIRLambdaFunctions(in: ctx).map(\.symbol))
        let lambdaCallArguments = adapter.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol?, _, args, _, _, _, _, _) = instruction,
                  lambdaSymbols.contains(symbol)
            else { return nil }
            return args
        }
        let lambdaArgs = try #require(lambdaCallArguments.first)
        #expect(lambdaArgs.count == parameterCount + 2)
        #expect(lambdaArgs[0] == captureLoad)
        let receiverCastOperand = try #require(adapter.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, args, result, _, _, _, _) = instruction,
                  result == lambdaArgs[1]
            else { return nil }
            return args.first
        }.first)
        #expect(
            resolveForwardedSymbolRef(receiverCastOperand, in: adapter.body, module: module)
                == adapter.params[1].symbol
        )
    }

    @Test
    func testRuntimeSuppliedScopeReceiverLiteralsKeepLauncherABI() throws {
        let ctx = try kirContext(from: """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val bonus = 7
            launch { delay(1); println(bonus) }.join()
            println(async { delay(1); bonus }.await())
            println(withTimeout(1000L) { delay(1); bonus })
            println(withTimeoutOrNull(1000L) { delay(1); bonus })
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func testCoroutineLauncherCapturesEnclosingGenericReceiverSeparatelyFromScope() throws {
        let ctx = try kirContext(from: """
        import kotlinx.coroutines.*

        fun accept(scope: CoroutineScope) {}

        class Launcher<T>(val scope: CoroutineScope, var value: T) {
            fun read(): T = value
            fun start() = scope.launch {
                accept(this)
                println(read())
                println(value)
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let owner = try #require(ctx.symbol("Launcher"))
        let lambda = try #require(findKIRLambdaFunctions(in: ctx).first { function in
            function.body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return callee == ctx.interner.intern("accept")
            }
        })
        let capture = try #require(lambda.params.first { param in
            guard case let .classType(type) = sema.types.kind(of: param.type) else { return false }
            return type.classSymbol == owner
        })
        #expect(lambda.body.contains { instruction in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  let receiver = arguments.first,
                  case let .symbolRef(symbol) = module.arena.expr(receiver)
            else { return false }
            return symbol == capture.symbol
        })
        #expect(lambda.body.contains { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == ctx.interner.intern("accept"),
                  let receiver = arguments.first,
                  let type = module.arena.exprType(receiver),
                  case let .classType(classType) = sema.types.kind(of: type)
            else { return false }
            return classType.classSymbol != owner
        })
    }

    @Test(arguments: [false, true])
    func testRunBlockingReceiverDoesNotOccupyLauncherCaptureSlot(capturesLocal: Bool) throws {
        let ctx = try kirContext(from: """
        import kotlinx.coroutines.*

        fun accept(scope: CoroutineScope) {}

        fun main() {
            val value = 42
            runBlocking {
                accept(this)
                println(\(capturesLocal ? "value" : "0"))
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let lambda = try #require(findKIRLambdaFunctions(in: ctx).first { function in
            function.body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return callee == ctx.interner.intern("accept")
            }
        })
        #expect(lambda.params.count == (capturesLocal ? 2 : 1))
        let receiverParam = try #require(lambda.params.last)
        #expect(lambda.body.contains { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == ctx.interner.intern("accept"),
                  arguments.count == 1,
                  case let .symbolRef(symbol) = module.arena.expr(arguments[0])
            else { return false }
            return symbol == receiverParam.symbol
        })
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testCoroutineSingletonsRetainsGeneratedAPIsAndLoopElementType() throws {
        let source = """
        @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        import kotlin.coroutines.intrinsics.CoroutineSingletons

        fun main() {
            println(CoroutineSingletons.entries.size)
            println(CoroutineSingletons.valueOf("RESUMED").ordinal)
            for (value in CoroutineSingletons.values()) {
                println(value.name)
                println(value.ordinal)
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "intrinsics", "CoroutineSingletons"].map(ctx.interner.intern)
        let enumSymbol = try #require(sema.symbols.lookup(fqName: fqName))
        #expect(sema.symbols.isSourceBackedSymbol(enumSymbol))
        let module = try #require(ctx.kir)
        #expect(module.arena.declarations.contains { declaration in
            guard case let .nominalType(nominal) = declaration else { return false }
            return nominal.symbol == enumSymbol
        })
        let main = try findKIRFunction(named: "main", in: module, interner: ctx.interner)
        #expect(!main.body.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ["name", "ordinal"].contains(ctx.interner.resolve(callee))
        })
    }
}

extension BuildKIRRegressionTests {
    @Test func testExtensionFunctionValueArgumentGetsSuspendAdapter() throws {
        let source = """
        fun box(): String {
            val foo: String.(suspend () -> Unit) -> String = { this }
            val f: () -> Unit = {}
            return "OK".foo(f)
        }
        """
        let ctx = try kirContext(from: [source], includeStdlib: false)

        let module = try #require(ctx.kir)
        let adapters = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("kk_suspend_conversion_")
            else {
                return nil
            }
            return function
        }
        #expect(adapters.count == 1, "Expected one generated suspend-conversion adapter")
        #expect(adapters.first?.isSuspend == true)
    }
}
