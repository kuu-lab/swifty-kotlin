#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PropertyReadRewriteContractTests {
    @Test
    func externalReadDefaultAndExplicitInvocationKeepTheirDistinctBindingShapes() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let lowerer = fixture.driver.callLowerer
        let member = interner.intern("propertyProbe")
        let property = defineSemanticSymbol(in: fixture, kind: .property, fqName: ["probe", "propertyProbe"])
        let externalName = "fixture_property_probe"
        fixture.symbols.setExternalLinkName(externalName, for: property)
        fixture.symbols.setPropertyType(fixture.types.intType, for: property)
        let receiver = appendTypedExpr(.intLiteral(0, range), type: fixture.types.anyType, fixture: fixture)
        let receiverValue = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let argument = appendTypedExpr(.intLiteral(1, range), type: fixture.types.intType, fixture: fixture)
        let args = [CallArgument(expr: argument)]
        let read = appendTypedExpr(
            .memberCall(receiver: receiver, callee: member, typeArgs: [], args: [], range: range),
            type: fixture.types.intType, fixture: fixture
        )
        fixture.bindings.bindIdentifier(read, symbol: property)
        let invocation = appendTypedExpr(
            .memberCall(receiver: receiver, callee: member, typeArgs: [], args: args, range: range),
            type: fixture.types.booleanType, fixture: fixture
        )

        func check(_ result: KIRExprID?, type: TypeID, instructions: [KIRInstruction]) throws {
            let value = try #require(result)
            #expect(fixture.kirArena.exprType(value) == type)
            #expect(instructions == [
                .call(symbol: property, callee: interner.intern(externalName),
                      arguments: [receiverValue], result: value, canThrow: false),
            ])
        }
        var ordinary: [KIRInstruction] = []
        let ordinaryResult = lowerer.tryLowerExternalMemberPropertyRead(
            read, loweredReceiverID: receiverValue, receiverExpr: receiver, calleeName: member, args: [],
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            instructions: &ordinary
        )
        try check(ordinaryResult, type: fixture.types.intType, instructions: ordinary)
        var explicitNil: [KIRInstruction] = []
        let explicitNilResult = lowerer.tryLowerExternalMemberPropertyRead(
            read, loweredReceiverID: receiverValue, receiverExpr: receiver, calleeName: member, args: [],
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            instructions: &explicitNil, invocationProperty: nil
        )
        try check(explicitNilResult, type: fixture.types.intType, instructions: explicitNil)

        var invocationRead: [KIRInstruction] = []
        #expect(lowerer.tryLowerExternalMemberPropertyRead(
            invocation, loweredReceiverID: receiverValue, receiverExpr: receiver, calleeName: member, args: args,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            instructions: &invocationRead
        ) == nil)
        #expect(invocationRead.isEmpty)
        let invocationResult = lowerer.tryLowerExternalMemberPropertyRead(
            invocation, loweredReceiverID: receiverValue, receiverExpr: receiver, calleeName: member, args: args,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            instructions: &invocationRead, invocationProperty: (property, fixture.types.stringType)
        )
        try check(invocationResult, type: fixture.types.stringType, instructions: invocationRead)
    }

    @Test
    func respectsReadShapePriorityAndAvoidsGetterSelfCalls() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()

        func property(_ name: String, flags: SymbolFlags = []) -> SymbolID {
            let interned = interner.intern(name)
            let symbol = symbols.define(
                kind: .property, name: interned, fqName: [interned],
                declSite: nil, visibility: .public, flags: flags
            )
            symbols.setPropertyType(types.intType, for: symbol)
            return symbol
        }
        let constant = property("constant", flags: [.constValue])
        let constantWithGetter = property("constantWithGetter", flags: [.constValue])
        let computed = property("computed")
        symbols.setConstValueExprKind(.intLiteral(7), for: constant)
        symbols.setConstValueExprKind(.intLiteral(8), for: constantWithGetter)
        let constantGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: constantWithGetter)
        let computedGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: computed)
        let getterName = interner.intern("get")

        func reads(_ property: SymbolID) -> (load: KIRExprID, reference: KIRExprID, body: [KIRInstruction]) {
            let load = arena.appendTemporary(type: types.intType)
            let reference = arena.appendTemporary(type: types.intType)
            return (load, reference, [.loadGlobal(result: load, symbol: property),
                                      .constValue(result: reference, value: .symbolRef(property))])
        }
        let plainReads = reads(constant)
        let priorityReads = reads(constantWithGetter)
        let computedReads = reads(computed)
        let ownConstantReads = reads(constantWithGetter)
        let ownComputedReads = reads(computed)
        func function(_ symbol: SymbolID, _ name: String, _ body: [KIRInstruction]) -> KIRDeclID {
            arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: interner.intern(name), params: [],
                returnType: types.unitType, body: body + [.returnUnit],
                isSuspend: false, isInline: false
            )))
        }
        let caller = function(SymbolID(rawValue: 100), "caller", plainReads.body + priorityReads.body + computedReads.body)
        let ownConstant = function(constantGetter, "constantGetter", ownConstantReads.body)
        let ownComputed = function(computedGetter, "computedGetter", ownComputedReads.body)
        let module = KIRModule(files: [], arena: arena)
        try PropertyLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        func getter(_ symbol: SymbolID, _ result: KIRExprID) -> KIRInstruction {
            .call(symbol: symbol, callee: getterName, arguments: [], result: result, canThrow: false)
        }
        let callerExpected: [KIRInstruction] = [
            .constValue(result: plainReads.load, value: .intLiteral(7)),
            .constValue(result: plainReads.reference, value: .intLiteral(7)),
            getter(constantGetter, priorityReads.load),
            .constValue(result: priorityReads.reference, value: .intLiteral(8)),
            getter(computedGetter, computedReads.load),
            getter(computedGetter, computedReads.reference),
            .returnUnit,
        ]
        #expect(arena.decl(caller)?.function?.body == callerExpected)
        #expect(arena.decl(ownConstant)?.function?.body == [
            .constValue(result: ownConstantReads.load, value: .intLiteral(8)),
            .constValue(result: ownConstantReads.reference, value: .intLiteral(8)),
            .returnUnit,
        ])
        #expect(arena.decl(ownComputed)?.function?.body == ownComputedReads.body + [.returnUnit])
    }
}
#endif
