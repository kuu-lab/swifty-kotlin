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
@Suite
struct FunctionValueSAMWrapperLeanTests {

    @Test(arguments: [false, true])
    func callableSAMThunkPreservesInvocationParameterAndForwardedCalleeOrder(suspending: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let contextType = fixture.types.intType
        let receiverType = fixture.types.stringType
        let valueType = fixture.types.booleanType
        let interface = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["Fixture"], flags: [.funInterface])
        let interfaceType = fixture.types.make(.classType(ClassType(
            classSymbol: interface, args: [], nullability: .nonNull
        )))
        // Deliberately omit the interface's method: the existing path still
        // constructs the callable thunk but does not publish a SAM object.
        for returnType in [fixture.types.unitType, fixture.types.intType] {
            let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["fixtureTarget\(returnType.rawValue)"])
            fixture.symbols.setFunctionSignature(FunctionSignature(
                receiverType: receiverType, contextParameterTypes: [contextType],
                parameterTypes: [valueType], returnType: returnType, isSuspend: suspending
            ), for: target)
            let samFunctionType = fixture.types.make(.functionType(FunctionType(
                contextReceivers: [contextType], receiver: receiverType,
                params: [valueType], returnType: returnType, isSuspend: suspending
            )))
            let member = fixture.interner.intern("fixtureTarget\(returnType.rawValue)")
            let expr = appendTypedExpr(.callableRef(receiver: nil, member: member, range: makeRange()),
                                       type: interfaceType, fixture: fixture)
            fixture.bindings.bindIdentifier(expr, symbol: target)
            fixture.bindings.markSamConversion(expr)
            fixture.bindings.bindSamInterfaceType(expr, type: interfaceType)
            fixture.bindings.bindSamUnderlyingFunctionType(expr, type: samFunctionType)
            var emit = KIRLoweringEmitContext()
            _ = fixture.driver.lambdaLowerer.lowerCallableRefExpr(
                expr, receiverExpr: nil, memberName: member, shared: fixture.makeShared(), emit: &emit
            )

            let thunk = try #require(fixture.kirArena.declarations.compactMap(\.function).first { function in
                function.params.map(\.type) == [contextType, receiverType, valueType]
                    && function.body.contains { instruction in
                        if case let .call(symbol, _, _, _, _, _, _, _) = instruction { return symbol == target }
                        return false
                    }
            })
            #expect(thunk.isSuspend == suspending)
            #expect(thunk.returnType == returnType)
            let refs = thunk.body.dropFirst().prefix(3).compactMap { instruction -> KIRExprID? in
                if case let .constValue(result, .symbolRef(_)) = instruction { return result }
                return nil
            }
            try #require(refs.count == 3)
            let call = try #require(thunk.body.first { instruction in
                if case let .call(symbol, _, _, _, _, _, _, _) = instruction { return symbol == target }
                return false
            })
            guard case let .call(_, _, arguments, result, canThrow, _, _, _) = call else {
                Issue.record("SAM thunk must retain its direct target")
                continue
            }
            #expect(arguments == [refs[1], refs[0], refs[2]])
            #expect(!canThrow)
            let returned = try #require(thunk.body.dropLast().last)
            if returnType == fixture.types.unitType {
                #expect(returned == .returnUnit)
            } else {
                let callResult = try #require(result)
                #expect(returned == .returnValue(callResult))
            }
        }
    }

    @Test
    func syntheticImplementationRegistersSameInterfaceInBothTypeStores() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interface = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: ["fixture", "GenericInterface"]
        )
        let prefix = fixture.interner.intern("fixture")
        let name = fixture.interner.intern("SyntheticImplementation")
        let fqName = [prefix, name]
        let arguments: [TypeArg] = [
            .invariant(fixture.types.intType), .out(fixture.types.stringType),
            .in(fixture.types.anyType), .star,
        ]
        let symbol = fixture.driver.lambdaLowerer.defineSyntheticImplementation(
            named: name, fqName: fqName, interface: interface,
            args: arguments, sema: fixture.sema
        )

        let info = try #require(fixture.symbols.symbol(symbol))
        #expect(info.kind == .class)
        #expect(info.name == name)
        #expect(info.fqName == fqName)
        #expect(info.visibility == .private)
        #expect(info.flags.contains(.synthetic))
        #expect(info.declSite == nil)
        #expect(fixture.symbols.directSupertypes(for: symbol) == [interface])
        #expect(fixture.types.directNominalSupertypes(for: symbol) == [interface])
        #expect(fixture.symbols.supertypeTypeArgs(for: symbol, supertype: interface) == arguments)
        #expect(fixture.types.nominalSupertypeTypeArgs(for: symbol, supertype: interface) == arguments)
    }

    @Test
    func missingSuspendInvokeLeavesNoWrapperInstructions() throws {
        let context = try kirContext(from: """
        fun interface Action {
            suspend fun run(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int)
        }

        fun take(action: Action?) {}
        fun forward(action: (suspend (Int, Int, Int, Int, Int, Int, Int) -> Unit)?) {
            take(action)
        }
        """, includeStdlib: false)

        let sema = try #require(context.sema)
        #expect(sema.bindings.samConversionExprs.count == 1)
        let kir = try #require(context.kir)
        let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let forward = try #require(functions.first { context.interner.resolve($0.name) == "forward" })
        let take = try #require(functions.first { context.interner.resolve($0.name) == "take" })
        try #require(forward.params.count == 1)
        let action = try #require(forward.params.first)
        let takeCalls = forward.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == take.symbol else { return nil }
            return arguments
        }
        try #require(takeCalls.count == 1)
        try #require(takeCalls[0].count == 1)
        let argument = takeCalls[0][0]
        #expect(kir.arena.expr(argument) == .symbolRef(action.symbol))
        #expect(kir.arena.exprType(argument) == action.type)
        #expect(!forward.body.contains {
            if case .jumpIfNotNull = $0 { return true }
            return false
        })
        // An unsupported invoke must not create even an unused suspend thunk
        // carrying the original function value followed by its seven inputs.
        #expect(!functions.contains { function in
            guard function.isSuspend, function.params.count == 8,
                  let capture = function.params.first,
                  case let .functionType(type) = sema.types.kind(of: capture.type) else { return false }
            return type.isSuspend && type.params.count == 7
        })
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
