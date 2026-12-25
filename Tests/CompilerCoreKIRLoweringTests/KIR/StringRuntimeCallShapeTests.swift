import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringRuntimeCallShapeTests {
    @Test(arguments: [false, true])
    func legacyStringCallUsesLoweredOperandsAndKeepsThrowPolicy(throwsOnConversion: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let text = fixture.types.stringType
        let receiver = appendTypedExpr(.stringLiteral(interner.intern("4.5"), range), type: text, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: text)
        let operandLiteral = interner.intern("rhs")
        let operand = appendTypedExpr(.stringLiteral(operandLiteral, range), type: text, fixture: fixture)
        let args = throwsOnConversion ? [] : [CallArgument(expr: operand)]
        let callee = interner.intern(throwsOnConversion ? "toDouble" : "compareTo")
        let returnType = throwsOnConversion ? fixture.types.doubleType : fixture.types.intType
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: callee, typeArgs: [], args: args, range: range),
            type: returnType,
            fixture: fixture
        )

        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: callee, args: args, ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        let last = try #require(instructions.last)
        guard case let .call(symbol, _, operands, returned, canThrow, thrownResult, _, _) = last else {
            Issue.record("Expected one direct runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(returned == result)
        #expect(canThrow == throwsOnConversion)
        #expect(thrownResult == nil)
        if throwsOnConversion {
            #expect(instructions.count == 1)
            #expect(operands == [loweredReceiver])
        } else {
            try #require(instructions.count == 2)
            guard case let .constValue(loweredOperand, .stringLiteral(literal)) = instructions[0] else {
                Issue.record("Expected the original operand to be lowered once")
                return
            }
            #expect(literal == operandLiteral)
            #expect(operands == [loweredReceiver, loweredOperand])
        }
    }
}
