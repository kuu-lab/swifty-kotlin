import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CheckedCollectionConversionsTests {
    @Test(arguments: ["toList", "toTypedArray"])
    func compatibilityCallPropagatesIteratorExceptions(operation: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let isList = operation == "toList"
        let receiverType: TypeID
        if isList {
            receiverType = fixture.types.anyType
        } else {
            let set = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "Set"])
            receiverType = fixture.types.make(.classType(ClassType(
                classSymbol: set, args: [.invariant(fixture.types.intType)], nullability: .nonNull
            )))
        }
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        fixture.bindings.markCollectionExpr(receiver)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let name = interner.intern(operation)
        let expr = appendTypedExpr(
            .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            expr, receiverExpr: receiver, calleeName: name, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        guard case let .call(symbol, callee, operands, returned, canThrow, thrownResult, _, _) = try #require(instructions.first) else {
            Issue.record("Expected receiver-only conversion runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(interner.resolve(callee) == (isList ? "__kk_collection_toList" : "__kk_collection_toTypedArray"))
        #expect(operands == [loweredReceiver])
        #expect(returned == result)
        #expect(canThrow)
        let thrown = try #require(thrownResult)
        #expect(instructions.contains { instruction in
            guard case let .rethrow(value) = instruction else { return false }
            return value == thrown
        })
    }
}
