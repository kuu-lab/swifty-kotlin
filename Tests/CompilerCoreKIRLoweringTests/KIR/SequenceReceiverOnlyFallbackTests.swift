import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceReceiverOnlyFallbackTests {
    @Test(arguments: [
        "constrainOnce", "sorted", "sortedDescending", "filterNotNull", "withIndex", "toHashSet", "shuffled",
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
        let runtimeName = "kk_sequence_" + memberName
        let range = makeRange()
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
            #expect(interner.resolve(callee) == runtimeName)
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
        if memberName == "shuffled" {
            let (_, randomInstructions) = lower(receiver: sequenceReceiver, args: [CallArgument(expr: argument)])
            guard case let .call(symbol, callee, arguments, _, canThrow, thrown, _, _) =
                try #require(randomInstructions.last)
            else {
                Issue.record("Expected the explicit random overload to keep the two-argument bridge")
                return
            }
            #expect(symbol == nil)
            #expect(interner.resolve(callee) == "kk_sequence_shuffled_random")
            #expect(arguments.count == 2)
            #expect(arguments.first == loweredReceiver)
            #expect(!canThrow)
            #expect(thrown == nil)
        }
        for (_, instructions) in [
            lower(receiver: unrelated),
            lower(receiver: sequenceReceiver, args: [CallArgument(expr: argument)]),
        ] {
            #expect(!instructions.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return interner.resolve(callee) == runtimeName
            })
        }
    }
}
