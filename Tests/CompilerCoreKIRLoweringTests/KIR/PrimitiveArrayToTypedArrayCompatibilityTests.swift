import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct PrimitiveArrayToTypedArrayCompatibilityTests {
    // Bypass Sema deliberately: primitive array toTypedArray requires a source
    // declaration in ordinary source, but KIR also accepts missing bindings.
    @Test(arguments: ["IntArray", "LongArray", "CharArray"])
    func unresolvedKIRRetainsReceiverOnlyRuntimeCall(_ arrayName: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let array = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", arrayName])
        let arrayType = fixture.types.make(
            .classType(ClassType(classSymbol: array, args: [], nullability: .nonNull))
        )
        let receiver = appendTypedExpr(.intLiteral(0, range), type: arrayType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: arrayType)
        let member = interner.intern("toTypedArray")
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: member, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType,
            fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: member, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        guard case let .call(symbol, name, arguments, returned, canThrow, thrown, _, _) = try #require(instructions.last) else {
            Issue.record("Expected a receiver-only runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(interner.resolve(name) == "__kk_array_copyOf")
        #expect(arguments == [loweredReceiver])
        #expect(returned == result)
        #expect(!canThrow)
        #expect(thrown == nil)
    }
}
