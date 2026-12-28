import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite("Callable invoke ABI Lean migration")
struct CallableInvokeABILeanTests {

    private func constantDefinitions(in body: [KIRInstruction]) -> [KIRExprID: KIRExprKind] {
        body.reduce(into: [:]) { definitions, instruction in
            guard case let .constValue(result, value) = instruction else { return }
            definitions[result] = value
        }
    }

    private func runtimeInvokeCall(
        named calleeName: String,
        in module: KIRModule,
        interner: StringInterner
    ) throws -> (function: KIRFunction, call: KIRCallSite) {
        for function in findAllKIRFunctions(in: module) {
            if let call = kirCalls(in: function.body).first(where: {
                interner.resolve($0.callee) == calleeName
            }) {
                return (function, call)
            }
        }
        Issue.record("Missing runtime invoke call \(calleeName)")
        throw NSError(domain: "CallableInvokeABILeanTests", code: 1)
    }

    @Test("Explicit context receiver, extension receiver, and value argument keep KIR order")
    func explicitExtensionReceiverOrdering() throws {
        let ctx = makeContextFromSource("""
        fun invokeExplicit(block: context(Int) Int.(Int) -> Int): Int = block(1, 10, 4)
        """, includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callableValueCalls.values.first)
        #expect(binding.contextArgumentCount == 1)
        #expect(binding.receiverArgumentOffset == 1)
        guard case let .functionType(functionType) = sema.types.kind(of: binding.functionType) else {
            Issue.record("Expected a function-typed callable invocation")
            return
        }
        #expect(functionType.contextReceivers.count == 1)
        #expect(functionType.receiver != nil)
        #expect(functionType.params.count == 1)

        let module = try #require(ctx.kir)
        let invocation = try runtimeInvokeCall(named: "kk_function_invoke_3", in: module, interner: ctx.interner)
        #expect(invocation.call.arguments.count == 4)
        let definitions = constantDefinitions(in: invocation.function.body)
        #expect(definitions[invocation.call.arguments[1]] == .intLiteral(1))
        #expect(definitions[invocation.call.arguments[2]] == .intLiteral(10))
        #expect(definitions[invocation.call.arguments[3]] == .intLiteral(4))
    }

    @Test(arguments: [false, true])
    func collectionAdapterRetainsOpaqueAndNonCapturingCallablePaths(known: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.unitType, isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(.nameRef(interner.intern("raw"), makeRange()), type: functionType, fixture: fixture)
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["probe", "raw"])
        if known {
            fixture.driver.ctx.registerCallableValue(
                callable, symbol: target, callee: interner.intern("raw"), captureArguments: [], hasClosureParam: false
            )
        }
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.makeCollectionHOFExpandedArguments(
            loweredArgID: callable, argExprID: source, sema: fixture.sema, arena: fixture.kirArena,
            interner: interner, instructions: &instructions
        )
        try #require(expanded.count == 2)
        if known {
            guard case let .symbolRef(adapter)? = fixture.kirArena.expr(expanded[0]) else {
                Issue.record("Expected a closure ABI adapter")
                return
            }
            #expect(adapter != target)
            #expect(fixture.kirArena.expr(expanded[1]) == .intLiteral(0))
            let function = try #require(fixture.kirArena.function(for: adapter))
            #expect(function.params.count == 1)
            #expect(kirCalls(in: function.body).contains { $0.symbol == target && $0.arguments.isEmpty })
        } else {
            let calls = kirCalls(in: instructions)
            try #require(calls.count == 2)
            #expect(calls.map(\.arguments) == [[callable], [callable]])
            #expect(calls[0].result == expanded[0])
            #expect(calls[1].result == expanded[1])
            #expect(calls[0].callee != calls[1].callee)
            #expect(calls.allSatisfy { !$0.canThrow && $0.thrownResult == nil })
        }
    }

    @Test("Bound callable invocation uses arity without the bound receiver")
    func boundCallableReferenceOrdering() throws {
        let ctx = makeContextFromSource("""
        context(c: Int) fun Int.plusContext(delta: Int): Int = delta + c
        fun invokeBound(bound: context(Int) (Int) -> Int): Int = bound(1, 4)
        fun useBound(): Int {
            val bound: context(Int) (Int) -> Int = 10::plusContext
            return invokeBound(bound)
        }
        """, includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callableValueCalls.values.first)
        guard case let .functionType(functionType) = sema.types.kind(of: binding.functionType) else {
            Issue.record("Expected a function-typed callable invocation")
            return
        }
        #expect(functionType.contextReceivers.count == 1)
        #expect(functionType.receiver == nil)
        #expect(functionType.params.count == 1)

        let module = try #require(ctx.kir)
        let invocation = try runtimeInvokeCall(named: "kk_function_invoke_2", in: module, interner: ctx.interner)
        #expect(invocation.call.arguments.count == 3)
        let definitions = constantDefinitions(in: invocation.function.body)
        #expect(definitions[invocation.call.arguments[1]] == .intLiteral(1))
        #expect(definitions[invocation.call.arguments[2]] == .intLiteral(4))
    }

    @Test("Unbound callable invocation passes the receiver slot before value arguments")
    func unboundCallableReferenceOrdering() throws {
        let ctx = makeContextFromSource("""
        context(c: Int) fun Int.plusContext(delta: Int): Int = delta + c
        fun invokeUnbound(block: context(Int) (Int, Int) -> Int): Int = block(1, 10, 4)
        fun useUnbound(): Int = invokeUnbound(Int::plusContext)
        """, includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callableValueCalls.values.first)
        guard case let .functionType(functionType) = sema.types.kind(of: binding.functionType) else {
            Issue.record("Expected a function-typed callable invocation")
            return
        }
        #expect(functionType.contextReceivers.count == 1)
        #expect(functionType.receiver == nil)
        #expect(functionType.params.count == 2)

        let module = try #require(ctx.kir)
        let invocation = try runtimeInvokeCall(named: "kk_function_invoke_3", in: module, interner: ctx.interner)
        #expect(invocation.call.arguments.count == 4)
        let definitions = constantDefinitions(in: invocation.function.body)
        #expect(definitions[invocation.call.arguments[1]] == .intLiteral(1))
        #expect(definitions[invocation.call.arguments[2]] == .intLiteral(10))
        #expect(definitions[invocation.call.arguments[3]] == .intLiteral(4))
    }

    @Test("Suspend callable invocation selects the suspend runtime ABI")
    func suspendCallableInvocation() throws {
        let ctx = makeContextFromSource("""
        suspend fun invokeSuspend(block: suspend context(Int) Int.(Int) -> Int): Int = block(1, 10, 4)
        """, includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let invocation = try runtimeInvokeCall(named: "kk_suspend_function_invoke_3", in: module, interner: ctx.interner)
        #expect(invocation.call.arguments.count == 4)
        let definitions = constantDefinitions(in: invocation.function.body)
        #expect(definitions[invocation.call.arguments[1]] == .intLiteral(1))
        #expect(definitions[invocation.call.arguments[2]] == .intLiteral(10))
        #expect(definitions[invocation.call.arguments[3]] == .intLiteral(4))
    }
}

#if canImport(Testing)
@Suite
struct CallableValueArgumentOrderTests {
    private static let source = """
    fun call(operate: (String, String) -> String): String = operate("left", "right")
    """

    @Test func ordinaryFunctionValueCallKeepsPositionalArguments() throws {
        let ctx = try kirContext(from: Self.source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callableValueCalls.values.first)
        #expect(binding.parameterMapping == [0: 0, 1: 1])

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "call", in: module, interner: ctx.interner)
        let arguments = try #require(body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, args, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_function_invoke_2"
            else { return nil }
            return args
        }.first)
        #expect(arguments.count == 3)
        #expect(arguments.dropFirst().map { module.arena.expr($0) } == [
            .stringLiteral(ctx.interner.intern("left")), .stringLiteral(ctx.interner.intern("right")),
        ])
    }

    @Test func normalizationRequiresACompleteBijectionAndValidArguments() throws {
        let ctx = try semaContext(from: Self.source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callableValueCalls.values.first)
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let first = KIRExprID(rawValue: 4)
        let second = KIRExprID(rawValue: 9)

        func normalize(_ arguments: [KIRExprID], _ mapping: [Int: Int]) -> [KIRExprID] {
            driver.callLowerer.normalizedCallableValueArguments(
                providedArguments: arguments,
                callableValueCallBinding: CallableValueCallBinding(
                    target: binding.target, functionType: binding.functionType, parameterMapping: mapping
                ),
                sema: sema
            )
        }

        let arguments = [first, second]
        let swapped = [0: 1, 1: 0]
        #expect(normalize(arguments, swapped) == [second, first])
        #expect(normalize([first], swapped) == [first])
        #expect(normalize([.invalid, second], swapped) == [.invalid, second])
        #expect(normalize([first, .invalid], swapped) == [first, .invalid])

        let malformedMappings = [
            [:], [0: 1], [0: 1, 1: 1], [0: 1, 1: 2], [0: 1, 1: -1],
            [0: 1, 2: 0], [0: 1, -1: 0], [0: 1, 1: 0, 2: 0],
        ]
        for mapping in malformedMappings {
            #expect(normalize(arguments, mapping) == arguments, "Mapping: \(mapping)")
        }
        #expect(driver.callLowerer.normalizedCallableValueArguments(
            providedArguments: arguments, callableValueCallBinding: nil, sema: sema
        ) == arguments)
    }
}
#endif
