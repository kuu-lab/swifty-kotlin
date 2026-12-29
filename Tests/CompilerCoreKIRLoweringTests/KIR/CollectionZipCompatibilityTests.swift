import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CollectionZipBindingTests {
    @Test
    func receiverInsertionKeepsRangeResolvedAndUnresolvedPrecedence() {
        let fixture = makeKIRDirectLoweringFixture()
        let receiverType = fixture.types.nullableAnyType
        let marked = appendTypedExpr(.intLiteral(0, makeRange()), type: receiverType, fixture: fixture)
        let unmarked = appendTypedExpr(.intLiteral(0, makeRange()), type: receiverType, fixture: fixture)
        fixture.bindings.markRangeExpr(marked)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let operand = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let plain = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "plain"])
        let extensionSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "extension"])
        let missingSignature = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "missing"])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: fixture.types.unitType), for: plain
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: receiverType, parameterTypes: [], returnType: fixture.types.unitType),
            for: extensionSymbol
        )

        let cases: [(ExprID, String, SymbolID?, Bool, [KIRExprID], Bool)] = [
            (marked, "sum", plain, false, [operand], true),  // Range wins even for a resolved non-extension.
            (unmarked, "sum", plain, true, [operand], false),
            (unmarked, "length", missingSignature, true, [operand], false),
            (unmarked, "ordinary", extensionSymbol, false, [operand], true),
            (unmarked, "toString", nil, false, [], true),  // Any receiver handling precedes the unresolved flag.
            (unmarked, "toString", nil, false, [operand], false),
            (unmarked, "length", nil, false, [operand], false),
            (unmarked, "length", nil, true, [operand], true),
            (unmarked, "notACompilerMember", nil, true, [operand], false),
        ]
        for (source, name, chosen, allowUnresolved, before, expected) in cases {
            var arguments = before
            fixture.driver.callLowerer.appendReceiverToMemberArguments(
                loweredReceiver, receiverExpr: source, calleeName: fixture.interner.intern(name),
                chosenCallee: chosen, prependReceiverForUnresolvedCollectionCall: allowUnresolved,
                sema: fixture.sema, interner: fixture.interner, arguments: &arguments
            )
            #expect(arguments == (expected ? [loweredReceiver] + before : before), "\(name)")
        }
    }

    @Test(arguments: ["List", "Set", "Array", "Iterable", "Collection"], [false, true])
    func selectedPairZipUsesKotlinAndUnboundCallsKeepTheBridge(_ family: String, arrayRHS: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        func nominalType(_ name: String) -> TypeID {
            let symbol = defineSemanticSymbol(
                in: fixture, kind: .interface,
                fqName: name == "Array" ? ["kotlin", name] : ["kotlin", "collections", name]
            )
            return fixture.types.make(
                .classType(ClassType(classSymbol: symbol, args: [.invariant(fixture.types.stringType)], nullability: .nonNull))
            )
        }
        let concrete = nominalType(family)
        let iterable = nominalType("Iterable")
        let receiver = appendTypedExpr(.intLiteral(0, range), type: concrete, fixture: fixture)
        let otherType = arrayRHS ? (family == "Array" ? concrete : nominalType("Array")) : iterable
        let other = appendTypedExpr(.intLiteral(1, range), type: otherType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: concrete)
        let calleeName = interner.intern("zip")
        let args = [CallArgument(expr: other)]

        func lower(withBinding selected: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let call = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: fixture.types.anyType, fixture: fixture
            )
            if let selected {
                if recovered {
                    fixture.bindings.bindCallableTarget(call, target: .symbol(selected))
                } else {
                    fixture.bindings.bindCall(
                        call, binding: CallBinding(chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: [0: 0])
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                call, receiverExpr: receiver, calleeName: calleeName, args: args, ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            let last = try #require(instructions.last)
            guard case let .call(symbol, name, arguments, returned, canThrow, thrown, _, _) = last else {
                Issue.record("Expected a direct pair-zip call")
                return (nil, calleeName)
            }
            #expect(arguments.count == 2)
            #expect(arguments.first == loweredReceiver)
            #expect(returned == result)
            if selected == nil || fixture.symbols.isSyntheticStubSymbol(selected ?? .invalid) {
                #expect(!canThrow)
                #expect(thrown == nil)
            }
            return (symbol, name)
        }

        let (fallbackSymbol, fallbackName) = try lower()
        #expect(fallbackSymbol == nil)
        #expect(interner.resolve(fallbackName) == "__kk_list_zip")

        let synthetic = defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["kotlin", "collections", "syntheticZip"], flags: .synthetic
        )
        let signature = FunctionSignature(
            receiverType: iterable, parameterTypes: [iterable], returnType: fixture.types.anyType
        )
        fixture.symbols.setFunctionSignature(signature, for: synthetic)
        let (syntheticSymbol, syntheticName) = try lower(withBinding: synthetic)
        #expect(syntheticSymbol == nil)
        #expect(syntheticName == fallbackName)

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: [interner.intern("kotlin"), interner.intern("collections"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(signature, for: source)
        for recovered in [false, true] {
            let (symbol, name) = try lower(withBinding: source, recovered: recovered)
            #expect(symbol == source)
            #expect(name == calleeName)
        }
    }
}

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
