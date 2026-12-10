@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite("Callable invoke ABI Lean migration")
struct CallableInvokeABILeanTests {
    private typealias Planner = LeanCallableInvokeABIPlanner
    private typealias Selection = LeanCallableInvokeABIPlanner.Selection

    private func legacySelection(
        contextReceiverCount: Int,
        valueParameterCount: Int,
        hasExtensionReceiver: Bool,
        isSuspend: Bool
    ) -> Selection {
        let arity = contextReceiverCount + (hasExtensionReceiver ? 1 : 0) + valueParameterCount
        if isSuspend {
            return arity <= 6 ? .suspend(arity: arity) : .fallback
        }
        return arity <= 22 ? .regular(arity: arity) : .fallback
    }

    @Test("Lean selection matches the legacy arity matrix")
    func parityWithLegacySelection() {
        for contextCount in 0 ... 8 {
            for parameterCount in 0 ... 8 {
                for hasReceiver in [false, true] {
                    for isSuspend in [false, true] {
                        let lean = Planner.authoritativeSelection(
                            contextReceiverCount: contextCount,
                            valueParameterCount: parameterCount,
                            hasExtensionReceiver: hasReceiver,
                            isSuspend: isSuspend
                        )
                        let legacy = legacySelection(
                            contextReceiverCount: contextCount,
                            valueParameterCount: parameterCount,
                            hasExtensionReceiver: hasReceiver,
                            isSuspend: isSuspend
                        )
                        #expect(
                            lean == legacy,
                            "context \(contextCount) params \(parameterCount) receiver \(hasReceiver) suspend \(isSuspend)"
                        )
                    }
                }
            }
        }
    }

    @Test("Regular and suspend upper boundaries fall back outside the runtime ABI")
    func upperBoundaryFallbacks() {
        #expect(Planner.authoritativeSelection(
            contextReceiverCount: 0, valueParameterCount: 22,
            hasExtensionReceiver: false, isSuspend: false
        ) == .regular(arity: 22))
        #expect(Planner.authoritativeSelection(
            contextReceiverCount: 0, valueParameterCount: 23,
            hasExtensionReceiver: false, isSuspend: false
        ) == .fallback)
        #expect(Planner.authoritativeSelection(
            contextReceiverCount: 0, valueParameterCount: 6,
            hasExtensionReceiver: false, isSuspend: true
        ) == .suspend(arity: 6))
        #expect(Planner.authoritativeSelection(
            contextReceiverCount: 0, valueParameterCount: 7,
            hasExtensionReceiver: false, isSuspend: true
        ) == .fallback)
        #expect(Planner.authoritativeSelection(
            contextReceiverCount: 2, valueParameterCount: 3,
            hasExtensionReceiver: true, isSuspend: false
        ) == .regular(arity: 6))
        #expect(Planner.authoritativeSelection(
            contextReceiverCount: 2, valueParameterCount: 3,
            hasExtensionReceiver: true, isSuspend: true
        ) == .suspend(arity: 6))
    }

    @Test("Runtime names preserve the legacy unsuffixed arity-one spellings")
    func runtimeNames() {
        #expect(Selection.regular(arity: 0).runtimeName == "kk_function_invoke_0")
        #expect(Selection.regular(arity: 1).runtimeName == "kk_function_invoke")
        #expect(Selection.regular(arity: 2).runtimeName == "kk_function_invoke_2")
        #expect(Selection.regular(arity: 22).runtimeName == "kk_function_invoke_22")
        #expect(Selection.suspend(arity: 0).runtimeName == "kk_suspend_function_invoke_0")
        #expect(Selection.suspend(arity: 1).runtimeName == "kk_suspend_function_invoke")
        #expect(Selection.suspend(arity: 2).runtimeName == "kk_suspend_function_invoke_2")
        #expect(Selection.suspend(arity: 6).runtimeName == "kk_suspend_function_invoke_6")
        #expect(Selection.fallback.runtimeName == nil)
    }

    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = CallableInvokeABIScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(CallableInvokeABIScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = CallableInvokeABIScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(CallableInvokeABIInput(
            contextReceiverCount: 2,
            valueParameterCount: 3,
            hasExtensionReceiver: 1,
            isSuspend: 1
        )) == CallableInvokeABIResult(family: 2, arity: 6))
    }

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
