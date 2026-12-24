import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ZipWithNextPairCompatibilityTests {
    @Test(arguments: [
        ("List<Int>", "values.zipWithNext()"),
        ("MutableList<Int>", "values.zipWithNext()"),
        ("List<Int>?", "values?.zipWithNext()"),
    ])
    func unboundPairsUseReceiverOnlyBridge(receiverType: String, call: String) throws {
        let ctx = try loweringContext(
            from: "fun adjacent(values: \(receiverType)) = \(call)",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "adjacent", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "__kk_list_zipWithNext"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrownResult, _, _) = calls[0] else {
            Issue.record("Expected the receiver-only adjacency bridge")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(!canThrow)
        #expect(thrownResult == nil)
    }

    @Test(arguments: ["List", "Set", "Array", "Iterable", "Collection"], [false, true])
    func pairBridgeKeepsItsShapeAndHonorsSelectedUserExtensions(
        family: String, hasUserBinding: Bool
    ) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let nominalReceiver = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: family == "Array" ? ["kotlin", family] : ["kotlin", "collections", family]
        )
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: nominalReceiver, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let member = interner.intern("zipWithNext")
        let selected = fixture.symbols.define(
            kind: .function, name: member, fqName: [interner.intern("user"), member],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(FunctionSignature(
            receiverType: receiverType, parameterTypes: [], returnType: fixture.types.stringType
        ), for: selected)
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: member, typeArgs: [], args: [], range: range),
            type: fixture.types.stringType, fixture: fixture
        )
        if hasUserBinding {
            fixture.bindings.bindCall(
                call, binding: CallBinding(chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: [:])
            )
        }
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: member, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        guard case let .call(symbol, name, arguments, returned, canThrow, thrownResult, _, _) = try #require(instructions.last) else {
            Issue.record("Expected the pair call")
            return
        }
        if hasUserBinding {
            #expect(symbol == selected)
            #expect(name == member)
        } else {
            #expect(symbol == nil)
            #expect(interner.resolve(name) == "__kk_list_zipWithNext")
            #expect(!canThrow)
            #expect(thrownResult == nil)
        }
        #expect(arguments == [loweredReceiver])
        #expect(returned == result)
    }
}
