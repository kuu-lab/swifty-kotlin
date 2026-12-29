#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
#endif
