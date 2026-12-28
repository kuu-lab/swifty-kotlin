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
extension CallableReflectionTypeDisplayTests {
    @Test
    func reflectedFunctionMemberScopePreservesLiftedTypeArgumentIdentity() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let types = fixture.types, symbols = fixture.symbols
        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Base"])
        let parameters = ["A", "B", "C"].map { defineSemanticSymbol(in: fixture, kind: .typeParameter, fqName: ["Base", $0]) }
        types.setNominalTypeParameterSymbols(parameters, for: owner)
        let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Base", "member"])
        symbols.setParentSymbol(owner, for: target)
        let child = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Child"])
        let childParameter = defineSemanticSymbol(in: fixture, kind: .typeParameter, fqName: ["Child", "X"])
        types.setNominalTypeParameterSymbols([childParameter], for: child)
        types.setNominalDirectSupertypes([owner], for: child)
        let childType = types.make(.typeParam(TypeParamType(symbol: childParameter, nullability: .nonNull)))
        types.setNominalSupertypeTypeArgs([.out(childType), .in(types.intType), .star, .invariant(types.stringType)], for: child, supertype: owner)
        let short = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Short"])
        types.setNominalDirectSupertypes([owner], for: short)
        types.setNominalSupertypeTypeArgs([.invariant(types.stringType)], for: short, supertype: owner)
        let star = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Star"])
        types.setNominalDirectSupertypes([owner], for: star)
        types.setNominalSupertypeTypeArgs([.star], for: star, supertype: owner)
        let unrelated = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Other"])
        let noParameters = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Other", "member"])
        symbols.setParentSymbol(unrelated, for: noParameters)
        let nonmember = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["top"])
        let lowerer = fixture.driver.lambdaLowerer
        let scope = try #require(lowerer.functionReferenceMemberScope(targetSymbol: target, receiverClassSymbol: child, sema: fixture.sema))
        let a = try #require(scope.typeVarBySymbol[parameters[0]])
        let b = try #require(scope.typeVarBySymbol[parameters[1]])
        let c = try #require(scope.typeVarBySymbol[parameters[2]])
        #expect(scope.substitution == [a: childType, b: types.intType])
        #expect(scope.substitution[c] == nil)
        let shortScope = try #require(lowerer.functionReferenceMemberScope(targetSymbol: target, receiverClassSymbol: short, sema: fixture.sema))
        #expect(shortScope.substitution == [a: types.stringType])
        #expect(lowerer.functionReferenceMemberScope(targetSymbol: target, receiverClassSymbol: star, sema: fixture.sema) == nil)
        #expect(lowerer.functionReferenceMemberScope(targetSymbol: target, receiverClassSymbol: unrelated, sema: fixture.sema) == nil)
        #expect(lowerer.functionReferenceMemberScope(targetSymbol: noParameters, receiverClassSymbol: unrelated, sema: fixture.sema) == nil)
        #expect(lowerer.functionReferenceMemberScope(targetSymbol: nonmember, receiverClassSymbol: child, sema: fixture.sema) == nil)
        #expect(lowerer.functionReferenceMemberScope(targetSymbol: nil, receiverClassSymbol: child, sema: fixture.sema) == nil)
        #expect(lowerer.functionReferenceMemberScope(targetSymbol: target, receiverClassSymbol: nil, sema: fixture.sema) == nil)

        let variable = TypeVarID(rawValue: Int32.min)
        let finalType = TypeID(rawValue: -1)
        #expect(LeanParser.liftedTypeArgumentSubstitution(variables: [variable, nil, variable, TypeVarID(rawValue: 9)],
            arguments: [.invariant(types.intType), .out(types.stringType), .in(finalType)]) == [variable: finalType])
    }
}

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
