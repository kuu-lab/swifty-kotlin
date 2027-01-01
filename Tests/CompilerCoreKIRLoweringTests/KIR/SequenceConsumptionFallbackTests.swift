@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceNonthrowingFallbackTests {
    @Test(arguments: [
        "sorted", "sortedDescending", "filterNotNull", "toHashSet", "shuffled",
        "contains", "indexOf", "lastIndexOf", "elementAtOrNull", "plusElement", "minus", "minusElement",
    ])
    func memberLoweringPreservesCompatibilityABIAndSourceBinding(_ memberName: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let sequence = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"]
        )
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence,
            args: [.invariant(fixture.types.intType)],
            nullability: .nullable
        )))
        let loweredReceiver = fixture.kirArena.appendTemporary(type: sequenceType)
        let calleeName = interner.intern(memberName)
        let runtimeName = switch memberName {
        case "plusElement": "kk_sequence_plus_element"
        case "minusElement": "kk_sequence_minus"
        default: "kk_sequence_" + memberName
        }
        let takesValue = ["contains", "indexOf", "lastIndexOf", "elementAtOrNull",
                          "plusElement", "minus", "minusElement"].contains(memberName)
        let range = makeRange()
        let argument = appendTypedExpr(.intLiteral(37, range), type: fixture.types.intType, fixture: fixture)
        let suppliedArgs = takesValue ? [CallArgument(expr: argument)] : []
        let wrongArityArgs = takesValue ? [] : [CallArgument(expr: argument)]
        let sequenceReceiver = appendTypedExpr(.intLiteral(0, range), type: sequenceType, fixture: fixture)
        let markedIterable = appendTypedExpr(.intLiteral(0, range), type: fixture.types.anyType, fixture: fixture)
        let unrelated = appendTypedExpr(.intLiteral(0, range), type: fixture.types.intType, fixture: fixture)
        fixture.bindings.markCollectionExpr(markedIterable)
        let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", memberName])
        let source = fixture.symbols.define(
            kind: .function, name: calleeName, fqName: [interner.intern("source"), calleeName],
            declSite: range, visibility: .public
        )
        for symbol in [tentative, source] {
            fixture.symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: sequenceType,
                    parameterTypes: takesValue ? [fixture.types.intType] : [],
                    returnType: sequenceType
                ),
                for: symbol
            )
        }

        func lower(
            receiver: ExprID,
            selected: SymbolID? = nil,
            recovered: Bool = false,
            args: [CallArgument] = []
        ) -> (KIRExprID, [KIRInstruction]) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: sequenceType, fixture: fixture
            )
            if let selected {
                if recovered {
                    fixture.bindings.bindCallableTarget(expr, target: .symbol(selected))
                } else {
                    fixture.bindings.bindCall(
                        expr, binding: CallBinding(
                            chosenCallee: selected, substitutedTypeArguments: [],
                            parameterMapping: args.count == 1 ? [0: 0] : [:]
                        )
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: calleeName, args: args,
                ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            return (result, instructions)
        }

        for (receiver, selected, recovered) in [
            (sequenceReceiver, nil as SymbolID?, false),
            (markedIterable, nil, false),
            (sequenceReceiver, tentative, false),
            (sequenceReceiver, tentative, true),
        ] {
            let (result, instructions) = lower(
                receiver: receiver, selected: selected, recovered: recovered, args: suppliedArgs
            )
            if memberName == "filterNotNull" {
                #expect(!extractCallees(from: instructions, interner: interner).contains(runtimeName))
                continue
            }
            #expect(instructions.count == suppliedArgs.count + 1)
            guard case let .call(symbol, callee, arguments, returned, canThrow, thrown, _, _) =
                try #require(instructions.last)
            else {
                Issue.record("Expected one compatibility call with no callback expansion")
                continue
            }
            #expect(symbol == nil)
            #expect(interner.resolve(callee) == runtimeName)
            #expect(arguments.first == loweredReceiver)
            #expect(arguments.count == suppliedArgs.count + 1)
            if takesValue, let value = arguments.dropFirst().first {
                #expect(fixture.kirArena.expr(value) == .intLiteral(37))
            }
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
        }

        let (_, boundInstructions) = lower(receiver: sequenceReceiver, selected: source, args: suppliedArgs)
        guard case let .call(symbol, callee, args, _, _, _, _, _) = try #require(boundInstructions.last) else {
            Issue.record("Expected the selected source declaration to lower as a call")
            return
        }
        #expect(symbol == source)
        #expect(callee == calleeName)
        #expect(args.first == loweredReceiver)
        #expect(args.count == suppliedArgs.count + 1)
        if takesValue, let value = args.dropFirst().first {
            #expect(fixture.kirArena.expr(value) == .intLiteral(37))
        }

        if memberName == "shuffled" {
            let randomArgs = [CallArgument(expr: argument)]
            for (receiver, selected, recovered) in [
                (sequenceReceiver, nil as SymbolID?, false),
                (markedIterable, nil, false),
                (sequenceReceiver, tentative, false),
                (sequenceReceiver, tentative, true),
            ] {
                let (result, randomInstructions) = lower(
                    receiver: receiver, selected: selected, recovered: recovered, args: randomArgs
                )
                #expect(randomInstructions.count == 2)
                guard case let .call(symbol, callee, arguments, returned, canThrow, thrown, _, _) =
                    try #require(randomInstructions.last)
                else {
                    Issue.record("Expected the explicit random overload to keep the two-argument bridge")
                    continue
                }
                #expect(symbol == nil)
                #expect(interner.resolve(callee) == "kk_sequence_shuffled_random")
                #expect(arguments.count == 2)
                #expect(arguments.first == loweredReceiver)
                if let value = arguments.dropFirst().first {
                    #expect(fixture.kirArena.expr(value) == .intLiteral(37))
                }
                #expect(returned == result)
                #expect(!canThrow)
                #expect(thrown == nil)
            }
            fixture.symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: sequenceType,
                    parameterTypes: [fixture.types.intType],
                    returnType: sequenceType
                ),
                for: source
            )
            let (_, boundRandomInstructions) = lower(receiver: sequenceReceiver, selected: source, args: randomArgs)
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) =
                try #require(boundRandomInstructions.last)
            else {
                Issue.record("Expected the selected random overload to preserve its source binding")
                return
            }
            #expect(symbol == source)
            #expect(callee == calleeName)
            #expect(arguments.first == loweredReceiver)
            #expect(arguments.count == 2)
            for (_, instructions) in [
                lower(receiver: unrelated, args: randomArgs),
                lower(receiver: sequenceReceiver, args: randomArgs + randomArgs),
            ] {
                #expect(!instructions.contains {
                    guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                    return interner.resolve(callee) == "kk_sequence_shuffled_random"
                })
            }
        }
        for (_, instructions) in [
            lower(receiver: unrelated, args: suppliedArgs),
            lower(receiver: sequenceReceiver, args: wrongArityArgs),
        ] {
            #expect(!instructions.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return interner.resolve(callee) == runtimeName
            })
        }
    }
    @Test
    func withIndexRequiresAndPreservesOrdinaryDeclaration() throws {
        _ = try semaContext(
            from: "fun probe(values: Sequence<Int>) = values.withIndex()",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "withIndex")],
            includeStdlib: false
        )
        let context = makeContextFromSource("""
        fun Sequence<Int>.withIndex(): Int = 72
        fun probe(values: Sequence<Int>): Int = values.withIndex()
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: "withIndex", in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
    }

}

@Suite
struct SequencePredicateSentinelTests {
    @Test(arguments: ["any", "none"])
    func onlyAnyUsesTheNoPredicateSentinel(_ member: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let name = fixture.interner.intern(member)
        let sequence = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"]
        )
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence,
            args: [.invariant(fixture.types.intType)],
            nullability: .nullable
        )))
        let loweredReceiver = fixture.kirArena.appendTemporary(type: sequenceType)
        let range = makeRange()
        let receiver = appendTypedExpr(.intLiteral(0, range), type: sequenceType, fixture: fixture)
        let markedIterable = appendTypedExpr(.intLiteral(0, range), type: fixture.types.anyType, fixture: fixture)
        let unrelated = appendTypedExpr(.intLiteral(0, range), type: fixture.types.intType, fixture: fixture)
        fixture.bindings.markCollectionExpr(markedIterable)
        let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", member])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: sequenceType, parameterTypes: [], returnType: fixture.types.booleanType),
            for: tentative
        )

        func lower(_ receiver: ExprID, recovered: Bool = false) -> (KIRExprID, [KIRInstruction]) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
                type: fixture.types.booleanType, fixture: fixture
            )
            if recovered { fixture.bindings.bindCallableTarget(expr, target: .symbol(tentative)) }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: name, args: [],
                ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            return (result, instructions)
        }

        let runtimeName = "kk_sequence_" + member
        for (result, code) in [lower(receiver), lower(markedIterable), lower(receiver, recovered: true)] {
            if member == "none" {
                #expect(!extractCallees(from: code, interner: fixture.interner).contains(runtimeName))
                #expect(!code.contains {
                    if case .constValue(_, .intLiteral(0)) = $0 { return true }
                    return false
                })
                continue
            }
            try #require(code.count == 2)
            guard case let .constValue(zero, .intLiteral(0)) = code[0],
                  case let .call(symbol, callee, arguments, returned, canThrow, thrown, _, _) = code[1]
            else {
                Issue.record("Expected one sentinel constant followed by a compatibility call")
                continue
            }
            #expect(symbol == nil)
            #expect(fixture.interner.resolve(callee) == runtimeName)
            #expect(arguments == [loweredReceiver, zero, zero])
            #expect(fixture.kirArena.exprType(zero) == nil)
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
        }
        #expect(!extractCallees(from: lower(unrelated).1, interner: fixture.interner).contains(runtimeName))
    }

    @Test(arguments: ["any", "none"])
    func selectedKotlinMemberDoesNotUseTheSentinel(_ member: String) throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(): Boolean = false
        fun probe(values: Sequence<Int>) = values.\(member)()
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let function = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = $0 else { return false }
            return symbol == function.symbol && arguments.count == 1
        })
        #expect(!extractCallees(from: probe, interner: context.interner).contains("kk_sequence_" + member))
    }
}

@Suite
struct SequenceTerminalFallbackTests {
    @Test(arguments: ["firstOrNull", "count", "unzip"])
    func receiverOnlyFallbackKeepsTheRawThrowingEffect(_ member: String) throws {
        let element = switch member {
        case "unzip": "Pair<Int, Int>"
        default: "Int"
        }
        let context = makeContextFromSource("""
        fun probe(values: Sequence<\(element)>) = values.\(member)()
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let calls = body.filter {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return context.interner.resolve(callee) == "kk_sequence_" + member
        }
        #expect(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = try #require(calls.first) else {
            Issue.record("Expected one terminal fallback")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(canThrow)
        if member == "unzip" {
            let channel = try #require(thrown)
            #expect(body.contains { instruction in
                guard case let .rethrow(value) = instruction else { return false }
                return value == channel
            })
        } else {
            #expect(thrown == nil)
        }
    }

    @Test(arguments: ["firstOrNull", "unzip", "requireNoNulls"])
    func selectedSourceTerminalDoesNotUseTheCompatibilityBridge(_ member: String) throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(): Int = 72
        fun probe(values: Sequence<Int>) = values.\(member)()
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let function = try findKIRFunction(named: member, in: module, interner: context.interner)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(body.contains {
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = $0 else { return false }
            return symbol == function.symbol && arguments.count == 1
        })
        #expect(!extractCallees(from: body, interner: context.interner).contains("kk_sequence_" + member))
    }
}

@Suite
struct SequenceConstrainOnceFallbackTests {
    @Test
    func memberLoweringPreservesCompatibilityABIAndSourceBinding() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let sequence = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"]
        )
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence,
            args: [.invariant(fixture.types.intType)],
            nullability: .nullable
        )))
        let loweredReceiver = fixture.kirArena.appendTemporary(type: sequenceType)
        let calleeName = interner.intern("constrainOnce")
        let range = makeRange()
        let sequenceReceiver = appendTypedExpr(.intLiteral(0, range), type: sequenceType, fixture: fixture)
        let markedIterable = appendTypedExpr(.intLiteral(0, range), type: fixture.types.anyType, fixture: fixture)
        let unrelated = appendTypedExpr(.intLiteral(0, range), type: fixture.types.intType, fixture: fixture)
        fixture.bindings.markCollectionExpr(markedIterable)
        let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", "constrainOnce"])
        let source = fixture.symbols.define(
            kind: .function, name: calleeName, fqName: [interner.intern("source"), calleeName],
            declSite: range, visibility: .public
        )
        for symbol in [tentative, source] {
            fixture.symbols.setFunctionSignature(
                FunctionSignature(receiverType: sequenceType, parameterTypes: [], returnType: sequenceType),
                for: symbol
            )
        }

        func lower(
            receiver: ExprID,
            selected: SymbolID? = nil,
            recovered: Bool = false,
            args: [CallArgument] = []
        ) -> (KIRExprID, [KIRInstruction]) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: sequenceType, fixture: fixture
            )
            if let selected {
                if recovered {
                    fixture.bindings.bindCallableTarget(expr, target: .symbol(selected))
                } else {
                    fixture.bindings.bindCall(
                        expr, binding: CallBinding(
                            chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: [:]
                        )
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: calleeName, args: args,
                ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            return (result, instructions)
        }

        for (receiver, selected, recovered) in [
            (sequenceReceiver, nil as SymbolID?, false),
            (markedIterable, nil, false),
            (sequenceReceiver, tentative, false),
            (sequenceReceiver, tentative, true),
        ] {
            let (result, instructions) = lower(receiver: receiver, selected: selected, recovered: recovered)
            #expect(instructions.count == 1)
            guard case let .call(symbol, callee, arguments, returned, canThrow, thrown, _, _) =
                try #require(instructions.last)
            else {
                Issue.record("Expected one receiver-only compatibility call")
                continue
            }
            #expect(symbol == nil)
            #expect(interner.resolve(callee) == "kk_sequence_constrainOnce")
            #expect(arguments == [loweredReceiver])
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
        }

        let (_, boundInstructions) = lower(receiver: sequenceReceiver, selected: source)
        guard case let .call(symbol, callee, args, _, _, _, _, _) = try #require(boundInstructions.last) else {
            Issue.record("Expected the selected source declaration to lower as a call")
            return
        }
        #expect(symbol == source)
        #expect(callee == calleeName)
        #expect(args == [loweredReceiver])

        let argument = appendTypedExpr(.intLiteral(1, range), type: fixture.types.intType, fixture: fixture)
        for (_, instructions) in [
            lower(receiver: unrelated),
            lower(receiver: sequenceReceiver, args: [CallArgument(expr: argument)]),
        ] {
            #expect(!instructions.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return interner.resolve(callee) == "kk_sequence_constrainOnce"
            })
        }
    }
}
