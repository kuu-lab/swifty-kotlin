import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite("Callable invoke ABI Lean migration")
struct CallableInvokeABILeanTests {

    @Test
    func scalarInputPreservesArityLimitsAndReceiverCounts() {
        typealias Planner = LeanCallableInvokeABIPlanner
        let cases: [(Int, Int, Bool, Bool, Planner.Selection?)] = [
            (0, 0, false, false, .regular(arity: 0)),
            (2, 3, true, false, .regular(arity: 6)),
            (2, 19, true, false, .regular(arity: 22)),
            (2, 20, true, false, .fallback),
            (0, 0, false, true, .suspend(arity: 0)),
            (2, 3, true, true, .suspend(arity: 6)),
            (2, 4, true, true, .fallback),
            (-1, 0, false, false, nil),
            (0, -1, false, true, nil),
            (Int.max, Int.max, true, false, .fallback),
        ]
        for (context, parameters, receiver, suspend, expected) in cases {
            #expect(Planner.selection(
                contextReceiverCount: context, valueParameterCount: parameters,
                hasExtensionReceiver: receiver, isSuspend: suspend
            ) == expected)
        }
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
    @Test func argumentFreezeStopsAfterLastEffect() throws {
        let ctx = try kirContext(from: """
        class ArgumentProbe {
            fun combine(a: Int, b: Int, c: Int, d: Int, e: Int): Int = a + b + c + d + e
            operator fun invoke(a: Int, b: Int, c: Int, d: Int, e: Int): Int = combine(a, b, c, d, e)
        }
        class ArgumentHolder(val action: ArgumentProbe)
        fun combineTop(a: Int, b: Int, c: Int, d: Int, e: Int): Int = a + b + c + d + e
        fun topChanging(): Int {
            var x = 1
            return combineTop(x, x, if (x == 1) { x = 2; 3 } else 4, x, x)
        }
        fun topStable(): Int {
            var x = 1
            return combineTop(x, x, 3, x, x)
        }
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
        for (name, path, changing) in [
            ("memberChanging", ["ArgumentProbe", "combine"], true),
            ("memberStable", ["ArgumentProbe", "combine"], false),
            ("propertyChanging", ["ArgumentProbe", "invoke"], true),
            ("propertyStable", ["ArgumentProbe", "invoke"], false),
            ("topChanging", ["combineTop"], true), ("topStable", ["combineTop"], false),
        ] {
            let selected = try #require(sema.symbols.lookup(fqName: path.map(ctx.interner.intern)))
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

    @Test(arguments: [0, 1, 2, 3], [false, true])
    func capturePrepassKeepsOuterReceiverAndCallableTargetOrder(route: Int, alreadySeen: Bool) {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        func local(_ name: String) -> SymbolID {
            defineSemanticSymbol(in: fixture, kind: .local, fqName: [name])
        }
        func reference(_ name: String, _ symbol: SymbolID) -> ExprID {
            let expr = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern(name), range))
            fixture.bindings.bindIdentifier(expr, symbol: symbol)
            return expr
        }
        let seed = local("seed")
        let capture = alreadySeen ? seed : local("capture")
        let extensionReceiver = local("extension")
        let contextReceiver = local("context")
        let childSymbol = local("child")
        let argumentSymbol = local("argument")
        let child = reference("child", childSymbol)
        let argument = reference("argument", argumentSymbol)
        let args = [CallArgument(expr: argument)]
        let name = fixture.interner.intern("invoke")
        let expr: Expr = switch route {
        case 0: .call(callee: child, typeArgs: [], args: args, range: range)
        case 1: .callableRef(receiver: child, member: name, range: range)
        case 2: .memberCall(receiver: child, callee: name, typeArgs: [], args: args, range: range)
        default: .safeMemberCall(receiver: child, callee: name, typeArgs: [], args: args, range: range)
        }
        let root = fixture.astArena.appendExpr(expr)
        if route < 2 {
            fixture.bindings.markImplicitReceiverOuterReceiver(root, symbol: capture)
            fixture.bindings.markImplicitExtensionReceiver(root, symbol: extensionReceiver)
        } else {
            let type = fixture.types.make(.functionType(FunctionType(
                contextReceivers: [fixture.types.intType, fixture.types.intType],
                params: [fixture.types.intType], returnType: fixture.types.unitType
            )))
            fixture.bindings.bindCallableValueCall(root, binding: CallableValueCallBinding(
                target: .localValue(capture), functionType: type, parameterMapping: [0: 0],
                contextArgumentCount: 2, contextReceiverSymbols: [contextReceiver, capture]
            ))
        }
        var referenced = [seed]
        var seen: Set<SymbolID> = [seed]
        fixture.driver.lambdaLowerer.collectBoundIdentifierSymbols(
            in: root, ast: fixture.ast, sema: fixture.sema, referenced: &referenced, seen: &seen
        )
        let expected = [seed] + (alreadySeen ? [] : [capture])
            + [route < 2 ? extensionReceiver : contextReceiver, childSymbol] + (route == 1 ? [] : [argumentSymbol])
        #expect(referenced == expected)
        #expect(seen == Set(expected))
    }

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

    @Test(arguments: [-1, 0, 4, 7, 11, 15, 17, 20, 23, 24])
    func ordinaryCaptureChildrenKeepOrderAndImplicitReceiverDetection(implicitIndex: Int) {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let name = fixture.interner.intern("child")
        let symbols = (0..<25).map { defineSemanticSymbol(in: fixture, kind: .local, fqName: ["child\($0)"]) }
        let leaves = symbols.enumerated().map { index, symbol in
            let expr: Expr = index == implicitIndex
                ? .thisRef(label: nil, range)
                : .nameRef(fixture.interner.intern("child\(index)"), range)
            let id = fixture.astArena.appendExpr(expr)
            fixture.bindings.bindIdentifier(id, symbol: symbol)
            return id
        }
        func append(_ expr: Expr) -> ExprID { fixture.astArena.appendExpr(expr) }
        let roots = [
            append(.forExpr(loopVariable: name, iterable: leaves[0], body: leaves[1], range: range)),
            append(.doWhileExpr(body: leaves[2], condition: leaves[3], range: range)),
            append(.indexedAssign(receiver: leaves[4], indices: [leaves[5], leaves[6]], value: leaves[7], range: range)),
            append(.whenExpr(subject: leaves[8], branches: [
                WhenBranch(conditions: [leaves[9], leaves[10]], guard: leaves[11], body: leaves[12], range: range),
            ], elseExpr: leaves[13], range: range)),
            append(.tryExpr(body: leaves[14], catchClauses: [CatchClause(body: leaves[15], range: range)],
                            finallyExpr: leaves[16], range: range)),
            append(.localFunDecl(name: name, valueParams: [
                ValueParamDecl(name: name, type: nil, hasDefaultValue: true, defaultValue: leaves[17]),
            ], returnType: nil, body: .expr(leaves[18], range), isSuspend: false, range: range)),
            append(.stringTemplate(parts: [.literal(name), .expression(leaves[19]), .expression(leaves[20])], range: range)),
            append(.ifExpr(condition: leaves[21], thenExpr: leaves[22], elseExpr: leaves[23], range: range)),
            append(.returnExpr(value: nil, range: range)),
            append(.localDecl(name: name, isMutable: false, typeAnnotation: nil, initializer: nil, range: range)),
        ]
        let root = append(.blockExpr(statements: roots, trailingExpr: leaves[24], range: range))
        var referenced: [SymbolID] = []
        var seen: Set<SymbolID> = []
        fixture.driver.lambdaLowerer.collectBoundIdentifierSymbols(
            in: root, ast: fixture.ast, sema: fixture.sema, referenced: &referenced, seen: &seen
        )
        #expect(referenced == symbols)
        #expect(seen == Set(symbols))
        #expect(fixture.driver.lambdaLowerer.containsImplicitReceiverReference(in: root, ast: fixture.ast) == (implicitIndex >= 0))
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

extension CallableInvokeABILeanTests {
    @Test
    func callableReferenceFallbackKeepsCandidatePriorityAndLowestSymbol() {
        let fixture = makeKIRDirectLoweringFixture()
        let lowerer = fixture.driver.lambdaLowerer
        func nominal(_ name: String) -> (SymbolID, TypeID) {
            let symbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: [name])
            return (symbol, fixture.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull))))
        }
        func function(_ fqName: [String], receiver: TypeID? = nil) -> SymbolID {
            let symbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: fqName)
            fixture.symbols.setFunctionSignature(
                FunctionSignature(receiverType: receiver, parameterTypes: [], returnType: fixture.types.unitType),
                for: symbol
            )
            return symbol
        }
        func reference(_ name: String, receiver: ExprID? = nil) -> ExprID {
            appendTypedExpr(
                .callableRef(receiver: receiver, member: fixture.interner.intern(name), range: makeRange()),
                type: nil, fixture: fixture
            )
        }
        func select(_ name: String, receiver: ExprID? = nil) -> SymbolID? {
            lowerer.resolveCallableRefTargetSymbol(
                exprID: reference(name, receiver: receiver), receiverExpr: receiver,
                memberName: fixture.interner.intern(name), sema: fixture.sema
            )
        }
        let plain = function(["probe"])
        let extensionTarget = function(["probe"], receiver: fixture.types.anyType)
        let (base, baseType) = nominal("Base")
        let (child, childType) = nominal("Child")
        let (_, orphanType) = nominal("Orphan")
        fixture.symbols.setDirectSupertypes([base], for: child)
        let baseTarget = function(["Base", "probe"], receiver: baseType)
        let childTarget = function(["Child", "probe"], receiver: childType)
        let childReceiver = appendTypedExpr(.nameRef(fixture.interner.intern("child"), makeRange()), type: childType, fixture: fixture)
        let orphanReceiver = appendTypedExpr(.nameRef(fixture.interner.intern("orphan"), makeRange()), type: orphanType, fixture: fixture)
        #expect(plain != extensionTarget && baseTarget.rawValue < childTarget.rawValue)
        #expect(select("probe", receiver: childReceiver) == baseTarget)
        #expect(select("probe", receiver: orphanReceiver) == extensionTarget)
        #expect(select("probe") == plain)

        _ = defineSemanticSymbol(in: fixture, kind: .property, fqName: ["ignored", "fallback"])
        let shortNameFirst = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: ["first", "fallback"])
        _ = function(["second", "fallback"])
        #expect(select("fallback") == shortNameFirst)
        #expect(select("absent") == nil)

        let bound = reference("probe", receiver: childReceiver)
        fixture.bindings.bindIdentifier(bound, symbol: childTarget)
        #expect(lowerer.resolveCallableRefTargetSymbol(
            exprID: bound, receiverExpr: childReceiver, memberName: fixture.interner.intern("probe"), sema: fixture.sema
        ) == childTarget)
    }

    @Test
    func callableReferenceOwnerSearchHandlesDiamondCycleAndWideFrontier() {
        let fixture = makeKIRDirectLoweringFixture()
        let lowerer = fixture.driver.lambdaLowerer
        func nominal(_ name: String) -> (SymbolID, TypeID) {
            let symbol = defineSemanticSymbol(in: fixture, kind: .interface, fqName: [name])
            return (symbol, fixture.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull))))
        }
        func member(_ owner: String, _ name: String, receiver: TypeID) -> SymbolID {
            let symbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: [owner, name])
            fixture.symbols.setFunctionSignature(
                FunctionSignature(receiverType: receiver, parameterTypes: [], returnType: fixture.types.unitType),
                for: symbol
            )
            return symbol
        }
        func select(_ name: String, on type: TypeID) -> SymbolID? {
            let receiver = appendTypedExpr(.nameRef(fixture.interner.intern("receiver"), makeRange()), type: type, fixture: fixture)
            let reference = appendTypedExpr(
                .callableRef(receiver: receiver, member: fixture.interner.intern(name), range: makeRange()),
                type: nil, fixture: fixture
            )
            return lowerer.resolveCallableRefTargetSymbol(
                exprID: reference, receiverExpr: receiver,
                memberName: fixture.interner.intern(name), sema: fixture.sema
            )
        }

        let (top, topType) = nominal("Top")
        let (left, _) = nominal("Left")
        let (right, rightType) = nominal("Right")
        let (bottom, bottomType) = nominal("Bottom")
        fixture.symbols.setDirectSupertypes([top], for: left)
        fixture.symbols.setDirectSupertypes([top], for: right)
        fixture.symbols.setDirectSupertypes([left, right], for: bottom)
        let topTarget = member("Top", "diamond", receiver: topType)
        _ = member("Right", "diamond", receiver: rightType)
        #expect(select("diamond", on: bottomType) == topTarget)

        let (first, firstType) = nominal("First")
        let (second, secondType) = nominal("Second")
        let (third, thirdType) = nominal("Third")
        fixture.symbols.setDirectSupertypes([second], for: first)
        fixture.symbols.setDirectSupertypes([first, third], for: second)
        let thirdTarget = member("Third", "cycle", receiver: thirdType)
        #expect(select("cycle", on: firstType) == thirdTarget)
        #expect(select("cycle", on: secondType) == thirdTarget)

        let (root, rootType) = nominal("Root")
        let siblings = (0 ..< 500).map { nominal("Sibling\($0)") }
        fixture.symbols.setDirectSupertypes(siblings.map(\.0), for: root)
        let lastTarget = member("Sibling499", "wide", receiver: siblings[499].1)
        #expect(select("wide", on: rootType) == lastTarget)
        #expect(select("absent", on: rootType) == nil)
    }
}
#endif
