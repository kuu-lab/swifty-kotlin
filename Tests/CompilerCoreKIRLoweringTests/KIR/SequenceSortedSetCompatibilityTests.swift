import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceSortedSetCompatibilityTests {
    enum Binding: CaseIterable {
        case none, direct, recovered
    }

    @Test(arguments: [false, true], Binding.allCases)
    func sortedSetFallbackIsReceiverOnlyAndNonthrowing(markedIterable: Bool, binding: Binding) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let name = interner.intern("toSortedSet")
        let sequence = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiverType = markedIterable ? fixture.types.anyType : sequenceType
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        if markedIterable {
            fixture.bindings.markCollectionExpr(receiver)
        }
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let expr = appendTypedExpr(
            .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        if binding != .none {
            let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", "toSortedSet"])
            fixture.symbols.setFunctionSignature(FunctionSignature(
                receiverType: receiverType, parameterTypes: [], returnType: fixture.types.anyType
            ), for: tentative)
            if binding == .recovered {
                fixture.bindings.bindCallableTarget(expr, target: .symbol(tentative))
            } else {
                fixture.bindings.bindCall(
                    expr, binding: CallBinding(chosenCallee: tentative, substitutedTypeArguments: [], parameterMapping: [:])
                )
            }
        }
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            expr, receiverExpr: receiver, calleeName: name, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        try #require(instructions.count == 1)
        guard case let .call(symbol, callee, operands, returned, canThrow, thrownResult, _, _) = instructions[0] else {
            Issue.record("Expected the receiver-only nonthrowing sorted-set bridge")
            return
        }
        #expect(symbol == nil)
        #expect(interner.resolve(callee) == "kk_sequence_toSortedSet")
        #expect(operands == [loweredReceiver])
        #expect(returned == result)
        #expect(!canThrow)
        #expect(thrownResult == nil)
    }
}
