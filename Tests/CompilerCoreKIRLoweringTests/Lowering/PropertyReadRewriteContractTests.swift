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
        let receiverOnly = property("receiverOnly")
        let writable = property("writable")
        symbols.setConstValueExprKind(.intLiteral(7), for: constant)
        symbols.setConstValueExprKind(.intLiteral(8), for: constantWithGetter)
        let constantGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: constantWithGetter)
        let computedGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: computed)
        let receiverGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: receiverOnly)
        let writableSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: writable)
        let fieldName = interner.intern("$backing_writable")
        let field = symbols.define(kind: .backingField, name: fieldName, fqName: [fieldName],
                                   declSite: nil, visibility: .private)
        symbols.setBackingFieldSymbol(field, for: writable)
        let getterName = interner.intern("get")
        let setterName = interner.intern("set")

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
        let receiverReads = reads(receiverOnly)
        let assigned = arena.appendExpr(.intLiteral(9), type: types.intType)
        let backing = arena.appendExpr(.symbolRef(field), type: types.intType)
        let assignment: [KIRInstruction] = [.constValue(result: assigned, value: .intLiteral(9)),
                                           .copy(from: assigned, to: backing)]
        func parameter(_ raw: Int32) -> KIRParameter {
            KIRParameter(symbol: SymbolID(rawValue: raw), type: types.intType)
        }
        func function(_ symbol: SymbolID, _ name: String, _ body: [KIRInstruction],
                      params: [KIRParameter] = []) -> KIRDeclID {
            arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: interner.intern(name), params: params,
                returnType: types.unitType, body: body + [.returnUnit],
                isSuspend: false, isInline: false
            )))
        }
        let caller = function(SymbolID(rawValue: 100), "caller", plainReads.body + priorityReads.body
                              + computedReads.body + receiverReads.body + assignment)
        let ownConstant = function(constantGetter, "constantGetter", ownConstantReads.body)
        let ownComputed = function(computedGetter, "computedGetter", ownComputedReads.body)
        _ = function(computedGetter, "duplicateWithReceiver", [], params: [parameter(101)])
        _ = function(receiverGetter, "receiverGetter", [], params: [parameter(102)])
        let setter = function(writableSetter, "setter", [], params: [parameter(103)])
        _ = arena.appendDecl(.global(KIRGlobal(symbol: field, type: types.intType)))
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
        ] + receiverReads.body + [
            .constValue(result: assigned, value: .intLiteral(9)),
            .call(symbol: writableSetter, callee: setterName, arguments: [assigned], result: nil, canThrow: false),
            .returnUnit,
        ]
        #expect(arena.decl(caller)?.function?.body == callerExpected)
        #expect(arena.decl(ownConstant)?.function?.body == [
            .constValue(result: ownConstantReads.load, value: .intLiteral(8)),
            .constValue(result: ownConstantReads.reference, value: .intLiteral(8)),
            .returnUnit,
        ])
        #expect(arena.decl(ownComputed)?.function?.body == ownComputedReads.body + [.returnUnit])
        #expect(arena.decl(setter)?.function?.body == [.returnUnit])
    }
}

@Suite
struct StdlibDelegateKindDetectionTests {
    struct FactoryCases: Sendable {
        let name: String
        let bareName: StdlibDelegateKind
        let bareCall: StdlibDelegateKind
        let memberCall: StdlibDelegateKind
    }

    @Test(arguments: [
        FactoryCases(name: "lazy", bareName: .lazy, bareCall: .lazy, memberCall: .custom),
        FactoryCases(name: "observable", bareName: .custom, bareCall: .observable, memberCall: .observable),
        FactoryCases(name: "vetoable", bareName: .custom, bareCall: .vetoable, memberCall: .vetoable),
        FactoryCases(name: "notNull", bareName: .custom, bareCall: .notNull, memberCall: .notNull),
        FactoryCases(name: "other", bareName: .custom, bareCall: .custom, memberCall: .custom),
    ])
    func selectsFactoryByExpressionShape(_ cases: FactoryCases) {
        let arena = ASTArena()
        let interner = StringInterner()
        let range = makeRange()
        let name = interner.intern(cases.name)
        let receiver = arena.appendExpr(.nameRef(interner.intern("receiver"), range))
        let bareName = arena.appendExpr(.nameRef(name, range))
        let bareCall = arena.appendExpr(.call(callee: bareName, typeArgs: [], args: [], range: range))
        let memberCall = arena.appendExpr(.memberCall(
            receiver: receiver, callee: name, typeArgs: [], args: [], range: range
        ))
        let wrappedMemberCall = arena.appendExpr(.call(
            callee: memberCall, typeArgs: [], args: [], range: range
        ))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)

        #expect(StdlibDelegateKind.detect(delegateExpr: bareName, ast: ast, interner: interner) == cases.bareName)
        #expect(StdlibDelegateKind.detect(delegateExpr: bareCall, ast: ast, interner: interner) == cases.bareCall)
        #expect(StdlibDelegateKind.detect(delegateExpr: memberCall, ast: ast, interner: interner) == cases.memberCall)
        #expect(StdlibDelegateKind.detect(delegateExpr: wrappedMemberCall, ast: ast, interner: interner) == cases.memberCall)
    }

    @Test func missingAndUnsupportedExpressionsAreCustom() {
        let arena = ASTArena()
        let interner = StringInterner()
        let range = makeRange()
        let lazyName = interner.intern("lazy")
        let bareName = arena.appendExpr(.nameRef(lazyName, range))
        let bareCall = arena.appendExpr(.call(callee: bareName, typeArgs: [], args: [], range: range))
        let callOfCall = arena.appendExpr(.call(callee: bareCall, typeArgs: [], args: [], range: range))
        let safeMemberCall = arena.appendExpr(.safeMemberCall(
            receiver: bareName, callee: interner.intern("observable"), typeArgs: [], args: [], range: range
        ))
        let invalid = ExprID(rawValue: .max)
        let invalidCall = arena.appendExpr(.call(callee: invalid, typeArgs: [], args: [], range: range))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)

        for expression in [nil, invalid, invalidCall, callOfCall, safeMemberCall] {
            #expect(StdlibDelegateKind.detect(delegateExpr: expression, ast: ast, interner: interner) == .custom)
        }
    }
}
#endif
