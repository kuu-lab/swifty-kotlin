@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MemberCallBoundaryClassificationTests {
    @Test
    func primitiveInvUsesOnlyTheEightIntegralKindsAndHonorsNullableReceiverPolicy() {
        let fixture = makeKIRDirectLoweringFixture()
        let integers: [PrimitiveType] = [.int, .long, .uint, .ulong, .ubyte, .ushort, .byte, .short]
        let primitives = integers + [.boolean, .char, .float, .double]
        let nullabilities: [Nullability] = [.nonNull, .nullable, .platformType]
        for primitive in primitives {
            for nullability in nullabilities {
                let type = fixture.types.make(.primitive(primitive, nullability))
                let expr = appendTypedExpr(.nameRef(fixture.interner.intern("value"), makeRange()), type: type, fixture: fixture)
                for nullableAllowed in [false, true] {
                    let expected = integers.contains(primitive) && (nullableAllowed || nullability == .nonNull)
                    #expect(fixture.driver.callLowerer.shouldLowerPrimitiveInv(
                        receiverExpr: expr, sema: fixture.sema, nullableReceiverAllowed: nullableAllowed
                    ) == expected)
                }
            }
        }
        let otherTypes: [TypeID?] = [nil, fixture.types.anyType, fixture.types.stringType, fixture.types.unitType]
        for type in otherTypes {
            let expr = appendTypedExpr(.nameRef(fixture.interner.intern("other"), makeRange()), type: type, fixture: fixture)
            for nullableAllowed in [false, true] {
                #expect(!fixture.driver.callLowerer.shouldLowerPrimitiveInv(
                    receiverExpr: expr, sema: fixture.sema, nullableReceiverAllowed: nullableAllowed
                ))
            }
        }
    }

    @Test
    func missingChosenMemberStillEmitsTheOrdinaryUnboundCall() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let receiverExpr = appendTypedExpr(
            .nameRef(fixture.interner.intern("receiver"), makeRange()), type: fixture.types.anyType, fixture: fixture
        )
        let receiver = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let result = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let callee = fixture.interner.intern("fixtureMember")
        var instructions: [KIRInstruction] = []
        fixture.driver.callLowerer.emitMemberCallInstruction(
            normalized: NormalizedCallResult(arguments: [], defaultMask: 0),
            callBinding: nil, chosenCallee: nil, calleeName: callee,
            receiver: MemberCallReceiver(expr: receiverExpr, loweredID: receiver), result: result,
            isSuperCall: false, qualifiedSuperType: nil, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, instructions: &instructions, arguments: [receiver],
            unboundCompatibilityCallee: callee
        )
        #expect(instructions == [.call(callee: callee, arguments: [receiver], result: result, canThrow: false)])
    }
}

@Suite
struct ExecutableEntryPointSignaturePlannerTests {
    private func mode(
        for source: String,
        omitSignature: Bool = false
    ) throws -> ExecutableEntryPointArgumentMode? {
        let context = makeContextFromSource(
            source,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runToKIR(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics.map(\.message))")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast,
            bindings: sema.bindings,
            arena: kir.arena,
            interner: context.interner,
            symbols: sema.symbols,
            entryPointFQName: nil
        ))
        let function = try #require(kir.arena.function(for: symbol))
        return ExecutableEntryPointSignaturePlanner.resolveMode(
            function: function,
            signature: omitSignature ? nil : sema.symbols.functionSignature(for: symbol),
            interner: context.interner,
            symbols: sema.symbols,
            types: sema.types
        )
    }

    @Test
    func noArgumentsDoNotNeedSignatureMetadata() throws {
        #expect(try mode(for: "fun main() {}", omitSignature: true) == .noArguments)
    }

    @Test(arguments: ["fun main(args: Array<String>) {}", "fun main(args: Array<out String>) {}"])
    func acceptsInvariantAndOutProjectedStringArrays(source: String) throws {
        #expect(try mode(for: source) == .stringArray)
    }

    @Test(arguments: [
        "fun main(value: Int) {}",
        "fun main(args: Array<Int>) {}",
        "fun main(args: Array<String>?) {}",
        "fun main(args: Array<String?>) {}",
        "fun main(args: Array<in String>) {}",
        "fun main(args: Array<*>) {}",
        "fun main(first: Int, second: Int) {}",
        "fun String.main(args: Array<String>) {}",
        "suspend fun main(args: Array<String>) {}",
        "fun <T> main(args: Array<String>) {}",
    ])
    func rejectsUnsupportedParameterOrSignature(source: String) throws {
        #expect(try mode(for: source) == nil)
    }
}

#if canImport(Testing)
@Suite
struct DefaultStubOwnerDecisionKIRTests {
    @Test(arguments: [0, 1, 2], [0, 1, 2])
    func defaultOwnerDecisionKeepsLazyLinkLookupOrder(selectedLink: Int, stubLink: Int) throws {
        for omitted in [false, true] {
            let fixture = makeKIRDirectLoweringFixture()
            let support = fixture.driver.callSupportLowerer
            let chosen = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["selected"])
            let explicitOwner = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["explicitOwner"])
            let base = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["base"])
            let laterOwner = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["laterOwner"])
            fixture.symbols.setOverrideDefaultsBaseSymbol(base, for: explicitOwner)
            let stub = support.defaultStubSymbol(for: base)
            let binding = CallBinding(chosenCallee: chosen, substitutedTypeArguments: [],
                                      parameterMapping: [:], defaultArgumentOwner: explicitOwner)
            var loaded: [SymbolID] = []
            fixture.symbols.setLazyImportedMetadataLoader { symbol in
                loaded.append(symbol)
                if symbol == chosen {
                    // The decision must already have captured the old owner
                    // before resolving the selected declaration's lazy link.
                    fixture.symbols.setOverrideDefaultsBaseSymbol(laterOwner, for: explicitOwner)
                    if selectedLink != 0 {
                        fixture.symbols.setExternalLinkName(selectedLink == 1 ? "" : "fixture_selected", for: symbol)
                    }
                } else if symbol == stub, stubLink != 0 {
                    fixture.symbols.setExternalLinkName(stubLink == 1 ? "" : "fixture_stub", for: symbol)
                }
            }
            defer { fixture.symbols.setLazyImportedMetadataLoader(nil) }

            let selected = support.selectedDefaultStubOwnerSymbol(
                for: chosen, hasOmittedDefaultArguments: omitted, sema: fixture.sema, callBinding: binding
            )
            let expected: SymbolID? = omitted && (selectedLink != 2 || stubLink != 0) ? base : nil
            #expect(selected == expected)
            let expectedLoads = omitted ? [chosen] + (selectedLink == 2 ? [stub] : []) : []
            #expect(loaded == expectedLoads)
            #expect(support.selectedDefaultStubOwnerSymbol(
                for: nil, hasOmittedDefaultArguments: true, sema: fixture.sema, callBinding: nil
            ) == nil)
            #expect(loaded == expectedLoads)
        }
    }
}

@Suite
struct ReifiedCallTokenPlanKIRTests {
    @Test(arguments: [false, true])
    func classLiteralUsesCanonicalCapturedOrSymbolToken(captured: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let parameter = defineSemanticSymbol(
            in: fixture, kind: .typeParameter, fqName: ["pkg", "T"], flags: [.reifiedTypeParameter]
        )
        let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter)
        let capturedToken: KIRExprID? = captured ? fixture.kirArena.appendTemporary(type: fixture.types.intType) : nil
        if let capturedToken {
            fixture.driver.ctx.setLocalValue(capturedToken, for: tokenSymbol)
        }
        let type = fixture.types.make(.typeParam(TypeParamType(symbol: parameter)))
        let expression = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("T"), makeRange()))
        var instructions: [KIRInstruction] = []
        _ = fixture.driver.callLowerer.lowerKClassReflectMemberCall(
            expression, classRefTargetType: type, memberName: "simpleName", args: [],
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            propertyConstantInitializers: [:], instructions: &instructions
        )
        let create = try #require(kirCalls(in: instructions).first {
            $0.callee == KIRRuntimeFunction.kClassCreate.name(in: fixture.interner)
        })
        let token = try #require(create.arguments.first)
        if let capturedToken {
            #expect(token == capturedToken)
            #expect(!instructions.contains {
                if case let .constValue(_, .symbolRef(symbol)) = $0 { return symbol == tokenSymbol }
                return false
            })
        } else {
            #expect(fixture.kirArena.expr(token) == .symbolRef(tokenSymbol))
            #expect(fixture.kirArena.exprType(token) == fixture.types.intType)
            #expect(instructions.first == .constValue(result: token, value: .symbolRef(tokenSymbol)))
        }
    }

    @Test func sourceCallsForwardNullableAndDefinitelyNonNullReifiedTypesAndEraseUnreifiedTypes() throws {
        let source = """
        inline fun <reified T> consume(value: T): Int = 0
        inline fun <reified T> nullableForward(value: T?): Int = consume<T?>(value)
        inline fun <reified U> typedIntersection(value: U & Any): Int = consume<U & Any>(value)
        fun <U> erasedIntersection(value: U & Any): Int = consume<U & Any>(value)
        fun main() {}
        """
        let ctx = try kirContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let consume = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("consume")]))
        let anyToken = RuntimeTypeCheckToken.encode(type: sema.types.anyType, sema: sema, interner: ctx.interner)

        func callArguments(from callerName: String) throws -> (KIRFunction, [KIRExprID]) {
            let caller = try findKIRFunction(named: callerName, in: module, interner: ctx.interner)
            let calls = caller.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction, symbol == consume else { return nil }
                return arguments
            }
            try #require(calls.count == 1)
            return (caller, try #require(calls.first))
        }

        let (nullableCaller, nullableArguments) = try callArguments(from: "nullableForward")
        try #require(nullableArguments.count == 3)
        let nullableToken = nullableArguments[1]
        let nullableParameter = try #require(sema.symbols.functionSignature(for: nullableCaller.symbol)?.typeParameterSymbols.first)
        let forwardedToken = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: nullableParameter)
        #expect(nullableCaller.body.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction,
                  result == nullableToken else { return false }
            return arguments.compactMap(module.arena.expr) == [
                .symbolRef(forwardedToken), .intLiteral(RuntimeTypeCheckToken.nullableFlag),
            ]
        })

        let (typedCaller, typedArguments) = try callArguments(from: "typedIntersection")
        try #require(typedArguments.count == 3)
        let typedParameter = try #require(sema.symbols.functionSignature(for: typedCaller.symbol)?.typeParameterSymbols.first)
        let typedTokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typedParameter)
        #expect(module.arena.expr(typedArguments[1]) == .symbolRef(typedTokenSymbol))
        let typedKTypeSymbol = SyntheticSymbolScheme.reifiedKTypeSymbol(for: typedParameter)
        #expect(typedCaller.body.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction else { return false }
            return arguments.first.flatMap(module.arena.expr) == .symbolRef(typedKTypeSymbol)
                && result == typedArguments[2]
        })

        let (erasedCaller, erasedArguments) = try callArguments(from: "erasedIntersection")
        try #require(erasedArguments.count == 3)
        #expect(module.arena.expr(erasedArguments[1]) == .intLiteral(anyToken))
        #expect(erasedCaller.body.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction else { return false }
            return arguments.first.flatMap(module.arena.expr) == .intLiteral(anyToken)
                && result == erasedArguments[2]
        })
    }
}
#endif
