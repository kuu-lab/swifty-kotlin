import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ChunkedSizeCompatibilityTests {
    @Test(arguments: ["List", "Set", "Array", "Iterable", "Collection"])
    func unboundChunkedSizePreservesReceiverAndThrownChannel(family: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let nominalReceiver = defineSemanticSymbol(
            in: fixture, kind: .interface,
            fqName: family == "Array" ? ["kotlin", family] : ["kotlin", "collections", family]
        )
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: nominalReceiver, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let size = appendTypedExpr(.intLiteral(2, range), type: fixture.types.intType, fixture: fixture)
        let member = interner.intern("chunked")
        let arguments = [CallArgument(expr: size)]
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: member, typeArgs: [], args: arguments, range: range),
            type: receiverType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: member, args: arguments, ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        let bridgeIndex = try #require(instructions.firstIndex { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(name) == "__kk_list_chunked"
        })
        guard case let .call(symbol, _, operands, returned, canThrow, thrownOpt, _, _) = instructions[bridgeIndex] else {
            Issue.record("Expected the receiver-plus-size bridge")
            return
        }
        #expect(symbol == nil)
        try #require(operands.count == 2)
        #expect(operands[0] == loweredReceiver)
        guard case .intLiteral(2) = fixture.kirArena.expr(operands[1]) else {
            Issue.record("Chunk size must be the second operand")
            return
        }
        #expect(returned == result)
        #expect(canThrow)
        let thrown = try #require(thrownOpt)
        #expect(fixture.kirArena.exprType(thrown) == fixture.types.nullableAnyType)
        let jumpIndex = bridgeIndex + 1
        try #require(instructions.indices.contains(jumpIndex))
        guard case let .jumpIfNotNull(value, target) = instructions[jumpIndex] else {
            Issue.record("The bridge must check the thrown slot immediately")
            return
        }
        #expect(value == thrown)
        let rethrowIndex = try #require(instructions.firstIndex { instruction in
            guard case let .label(label) = instruction else { return false }
            return label == target
        }) + 1
        try #require(instructions.indices.contains(rethrowIndex))
        guard case let .rethrow(value) = instructions[rethrowIndex] else {
            Issue.record("The exception branch must rethrow")
            return
        }
        #expect(value == thrown)
    }
}
