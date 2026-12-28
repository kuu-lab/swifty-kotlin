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
    @Test func memberAndNominalPropertyArgumentFreezeStopsAfterLastEffect() throws {
        let ctx = try kirContext(from: """
        class ArgumentProbe {
            fun combine(a: Int, b: Int, c: Int, d: Int, e: Int): Int = a + b + c + d + e
            operator fun invoke(a: Int, b: Int, c: Int, d: Int, e: Int): Int = combine(a, b, c, d, e)
        }
        class ArgumentHolder(val action: ArgumentProbe)
        fun memberChanging(probe: ArgumentProbe): Int {
            var x = 1
            return probe.combine(x, x, if (x == 1) { x = 2; 3 } else 4, x, x)
        }
        fun memberStable(probe: ArgumentProbe): Int {
            var x = 1
            return probe.combine(x, x, 3, x, x)
        }
        fun propertyChanging(holder: ArgumentHolder): Int {
            var x = 1
            return holder.action(x, x, if (x == 1) { x = 2; 3 } else 4, x, x)
        }
        fun propertyStable(holder: ArgumentHolder): Int {
            var x = 1
            return holder.action(x, x, 3, x, x)
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let property = try #require(sema.symbols.lookup(fqName: ["ArgumentHolder", "action"].map(ctx.interner.intern)))
        #expect(sema.bindings.invokeOperatorPropertyCalls.values.filter { $0.property == property }.count == 2)
        for (name, member, changing) in [
            ("memberChanging", "combine", true), ("memberStable", "combine", false),
            ("propertyChanging", "invoke", true), ("propertyStable", "invoke", false),
        ] {
            let selected = try #require(sema.symbols.lookup(fqName: ["ArgumentProbe", member].map(ctx.interner.intern)))
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let args = try #require(body.compactMap { instruction -> [KIRExprID]? in
                switch instruction {
                case let .call(symbol, _, arguments, _, _, _, _, _),
                     let .virtualCall(symbol, _, _, arguments, _, _, _, _):
                    return symbol == selected ? arguments : nil
                default: return nil
                }
            }.first)
            try #require(args.count >= 5)
            let values = Array(args.suffix(5))
            let local = values[3]
            #expect(values[4] == local)
            if changing {
                let first = try #require(body.firstIndex(of: .copy(from: local, to: values[0])))
                let second = try #require(body.firstIndex(of: .copy(from: local, to: values[1])))
                let write = try #require(body.lastIndex { instruction in
                    if case let .copy(_, to) = instruction { return to == local }
                    return false
                })
                #expect(first < second && second < write)
                #expect(values[0] != local && values[1] != local && values[0] != values[1])
            } else {
                #expect(values[0] == local && values[1] == local)
            }
        }
    }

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
