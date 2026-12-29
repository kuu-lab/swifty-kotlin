#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ControlFlowAndCallLowererDirectCoverageTests {
    @Test(arguments: [false, true], [false, true])
    func localInitializerSlotPreservesTypeAndCallableIdentity(isBareRead: Bool, widened: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(params: [], returnType: fixture.types.intType)))
        let initializerType = isBareRead ? functionType : fixture.types.intType
        let declaredType = widened ? fixture.types.anyType : initializerType
        let local = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["local"])
        fixture.symbols.setPropertyType(declaredType, for: local)
        let source = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["source"])
        let sourceValue = fixture.kirArena.appendTemporary(type: initializerType)
        fixture.driver.ctx.setLocalValue(sourceValue, for: source)
        fixture.driver.ctx.setLocalDeclaredType(initializerType, for: source)
        let callableSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["invoke"])
        let callee = fixture.interner.intern("invoke")
        if isBareRead {
            fixture.driver.ctx.registerCallableValue(
                sourceValue, symbol: callableSymbol, callee: callee, captureArguments: [], hasClosureParam: false
            )
        }
        let initializer = appendTypedExpr(
            isBareRead ? .nameRef(fixture.interner.intern("source"), makeRange()) : .intLiteral(42, makeRange()),
            type: initializerType, fixture: fixture
        )
        if isBareRead { fixture.bindings.bindIdentifier(initializer, symbol: source) }
        let decl = appendTypedExpr(.localDecl(
            name: fixture.interner.intern("local"), isMutable: false, typeAnnotation: nil,
            initializer: initializer, range: makeRange()
        ), type: fixture.types.unitType, fixture: fixture)
        fixture.bindings.bindIdentifier(decl, symbol: local)
        var instructions: [KIRInstruction] = []
        _ = fixture.driver.lowerExpr(
            decl, ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            propertyConstantInitializers: [:], instructions: &instructions
        )
        let slot = try #require(fixture.driver.ctx.localValue(for: local))
        #expect(fixture.kirArena.exprType(slot) == declaredType)
        let copies = instructions.filter { if case .copy = $0 { return true }; return false }
        #expect(copies.count == (isBareRead || widened ? 1 : 0))
        if isBareRead {
            #expect(slot != sourceValue && copies == [.copy(from: sourceValue, to: slot)])
            #expect(fixture.driver.ctx.callableValueInfo(for: slot)?.symbol == callableSymbol)
            #expect(fixture.driver.ctx.callableValueInfo(for: slot)?.callee == callee)
        } else {
            #expect(fixture.driver.ctx.callableValueInfo(for: slot) == nil)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func resultCallbackAdapterKeepsErasedReturn(
        hasCallableInfo: Bool, hasClosureParam: Bool
    ) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.booleanType,
            isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(
            .nameRef(fixture.interner.intern("block"), makeRange()),
            type: functionType, fixture: fixture
        )
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let closure = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let symbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "block"])
        if hasCallableInfo {
            fixture.driver.ctx.registerCallableValue(
                callable, symbol: symbol, callee: fixture.interner.intern("block"),
                captureArguments: [closure], hasClosureParam: hasClosureParam
            )
        }
        var instructions: [KIRInstruction] = []
        let arguments = fixture.driver.callLowerer.makeClosureThunkExpandedArguments(
            loweredArgID: callable, argExprID: source, returnsErasedValue: true,
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            instructions: &instructions
        )
        #expect(arguments.count == 2)
        guard case let .symbolRef(adapterSymbol)? = fixture.kirArena.expr(arguments[0]) else {
            Issue.record("Expected callback adapter function pointer")
            return
        }
        let adapter = try #require(fixture.kirArena.function(for: adapterSymbol))
        #expect(adapter.returnType == fixture.types.anyType)
        #expect(adapter.params.count == 1)
        #expect(arguments[1] == (hasCallableInfo ? closure : callable))
        #expect(adapter.body.contains {
            guard case .returnValue = $0 else { return false }
            return true
        })
        let call = try #require(kirCalls(in: adapter.body).first)
        if hasCallableInfo {
            #expect(call.symbol == symbol)
        } else {
            #expect(call.callee == KIRRuntimeFunction.functionInvoke(arity: 0).name(in: fixture.interner))
        }
        if !hasCallableInfo {
            #expect(adapter.body.contains {
                guard case .rethrow = $0 else { return false }
                return true
            })
        }
    }

    @Test func testControlFlowLowererCatchBindingAndLegacyTypeResolution() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()

        let catchExprID = fixture.astArena.appendExpr(.intLiteral(0, range))
        let catchClause = CatchClause(
            paramName: fixture.interner.intern("e"),
            paramType: fixture.astArena.appendTypeRef(.named(path: [fixture.interner.intern("Int")], args: [], nullable: false)),
            body: catchExprID,
            range: range
        )

        let boundSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["pkg", "e"])
        let boundType = fixture.types.make(.primitive(.int, .nonNull))
        fixture.bindings.bindCatchClause(
            catchExprID,
            binding: CatchClauseBinding(parameterSymbol: boundSymbol, parameterType: boundType)
        )

        let resolvedExisting = fixture.driver.controlFlowLowerer.resolveCatchClauseBinding(
            catchClause,
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner
        )
        #expect(resolvedExisting.parameterSymbol == boundSymbol)
        #expect(resolvedExisting.parameterType == boundType)

        let fallbackExprID = fixture.astArena.appendExpr(.intLiteral(1, range))
        let fallbackClause = CatchClause(
            paramName: fixture.interner.intern("x"),
            paramType: fixture.astArena.appendTypeRef(.named(path: [fixture.interner.intern("Long")], args: [], nullable: false)),
            body: fallbackExprID,
            range: range
        )
        let fallbackSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["pkg", "x"])
        fixture.bindings.bindIdentifier(fallbackExprID, symbol: fallbackSymbol)

        let resolvedFallback = fixture.driver.controlFlowLowerer.resolveCatchClauseBinding(
            fallbackClause,
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner
        )
        #expect(resolvedFallback.parameterSymbol == fallbackSymbol)
        #expect(fixture.types.kind(of: resolvedFallback.parameterType) == .primitive(.long, .nonNull))

        func namedRef(_ path: [String]) -> TypeRefID {
            fixture.astArena.appendTypeRef(
                .named(path: path.map { fixture.interner.intern($0) }, args: [], nullable: false)
            )
        }

        #expect(
            fixture.driver.controlFlowLowerer.resolveLegacyCatchClauseType(
                nil,
                ast: fixture.ast,
                sema: fixture.sema,
                interner: fixture.interner
            ) == fixture.types.anyType
        )

        let builtinNames = [
            ("Int", TypeKind.primitive(.int, .nonNull)),
            ("Float", TypeKind.primitive(.float, .nonNull)),
            ("Double", TypeKind.primitive(.double, .nonNull)),
            ("Boolean", TypeKind.primitive(.boolean, .nonNull)),
            ("Char", TypeKind.primitive(.char, .nonNull)),
            ("String", TypeKind.stringStruct(.nonNull)),
        ]

        for (name, expectedKind) in builtinNames {
            let resolved = fixture.driver.controlFlowLowerer.resolveLegacyCatchClauseType(
                namedRef([name]),
                ast: fixture.ast,
                sema: fixture.sema,
                interner: fixture.interner
            )
            #expect(fixture.types.kind(of: resolved) == expectedKind)
        }

        let classSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["CustomThrowable"])
        let resolvedClass = fixture.driver.controlFlowLowerer.resolveLegacyCatchClauseType(
            namedRef(["CustomThrowable"]),
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner
        )
        #expect(
            fixture.types.kind(of: resolvedClass) ==
            .classType(ClassType(classSymbol: classSymbol, args: [], nullability: .nonNull))
        )

        let qualifiedClassSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "QualifiedThrowable"])
        let resolvedQualified = fixture.driver.controlFlowLowerer.resolveLegacyCatchClauseType(
            namedRef(["pkg", "QualifiedThrowable"]),
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner
        )
        #expect(
            fixture.types.kind(of: resolvedQualified) ==
            .classType(ClassType(classSymbol: qualifiedClassSymbol, args: [], nullability: .nonNull))
        )

        let unresolvedType = fixture.driver.controlFlowLowerer.resolveLegacyCatchClauseType(
            namedRef(["MissingType"]),
            ast: fixture.ast,
            sema: fixture.sema,
            interner: fixture.interner
        )
        #expect(unresolvedType == fixture.types.errorType)

        #expect(fixture.driver.controlFlowLowerer.isCatchAllType(fixture.types.anyType, sema: fixture.sema))
        #expect(
            fixture.driver.controlFlowLowerer.isCatchAllType(fixture.types.nullableAnyType, sema: fixture.sema)
        )
        #expect(fixture.driver.controlFlowLowerer.isCatchAllType(fixture.types.errorType, sema: fixture.sema))
        #expect(!(fixture.driver.controlFlowLowerer.isCatchAllType(fixture.types.intType, sema: fixture.sema)))
    }

    @Test func testOnlyThrowableIsCatchAllClassType() {
        let fixture = makeKIRDirectLoweringFixture()
        func classType(_ name: String) -> TypeID {
            let symbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", name])
            return fixture.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let lowerer = fixture.driver.controlFlowLowerer
        let throwableType = classType("Throwable")
        let exceptionType = classType("Exception")
        let errorType = classType("Error")

        // The richer overload must keep the same early catch-all result for
        // builtins without resolving nominal symbols.
        for type in [fixture.types.anyType, fixture.types.nullableAnyType, fixture.types.errorType] {
            #expect(lowerer.isCatchAllType(type, sema: fixture.sema, interner: fixture.interner))
        }
        #expect(!lowerer.isCatchAllType(fixture.types.intType, sema: fixture.sema, interner: fixture.interner))
        let shadowSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["user", "Throwable"])
        let shadow = fixture.types.make(.classType(ClassType(classSymbol: shadowSymbol, args: [], nullability: .nonNull)))
        #expect(!lowerer.isCatchAllType(shadow, sema: fixture.sema, interner: fixture.interner))
        #expect(lowerer.isCatchAllType(throwableType, sema: fixture.sema, interner: fixture.interner))
        #expect(!lowerer.isCatchAllType(exceptionType, sema: fixture.sema, interner: fixture.interner))
        #expect(!lowerer.isCatchAllType(errorType, sema: fixture.sema, interner: fixture.interner))
    }

    @Test func testControlFlowLowererForwardersEmitInstructions() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()

        let boolType = fixture.types.make(.primitive(.boolean, .nonNull))
        let intType = fixture.types.make(.primitive(.int, .nonNull))

        let iterableExpr = fixture.astArena.appendExpr(.intLiteral(10, range))
        fixture.bindings.bindExprType(iterableExpr, type: intType)
        let bodyExpr = fixture.astArena.appendExpr(.intLiteral(1, range))
        fixture.bindings.bindExprType(bodyExpr, type: intType)

        let forExprID = fixture.astArena.appendExpr(
            .forDestructuringExpr(
                names: [fixture.interner.intern("item")],
                iterable: iterableExpr,
                body: bodyExpr,
                syntax: .parentheses,
                range: range
            )
        )
        let componentSymbol = defineSemanticSymbol(
            in: fixture,
            kind: .local,
            fqName: ["__for_destructuring_\(forExprID.rawValue)", "item"]
        )
        fixture.symbols.setPropertyType(intType, for: componentSymbol)

        let conditionA = fixture.astArena.appendExpr(.boolLiteral(true, range))
        fixture.bindings.bindExprType(conditionA, type: boolType)
        let conditionB = fixture.astArena.appendExpr(.boolLiteral(false, range))
        fixture.bindings.bindExprType(conditionB, type: boolType)

        let branches = [
            WhenBranch(conditions: [conditionA, conditionB], body: bodyExpr, range: range),
            WhenBranch(conditions: [conditionB], body: bodyExpr, range: range),
        ]
        let whenExprID = fixture.astArena.appendExpr(
            .whenExpr(
                subject: nil,
                branches: branches,
                elseExpr: bodyExpr,
                range: range
            )
        )
        fixture.bindings.bindExprType(whenExprID, type: intType)

        var lowered = KIRLoweringEmitContext([
            .call(
                callee: fixture.interner.intern("mayThrow"),
                arguments: [],
                result: nil,
                canThrow: false
            ),
        ])
        let exceptionSlot = fixture.kirArena.appendExpr(.temporary(3), type: fixture.types.anyType)
        let exceptionTypeSlot = fixture.kirArena.appendExpr(.temporary(4), type: intType)
        var emitted = KIRLoweringEmitContext()

        fixture.driver.controlFlowLowerer.appendThrowAwareInstructions(
            lowered,
            exceptionSlot: exceptionSlot,
            exceptionTypeSlot: exceptionTypeSlot,
            thrownTarget: 999,
            sema: fixture.sema,
            interner: fixture.interner,
            arena: fixture.kirArena,
            emit: &emitted
        )
        #expect(emitted.instructions.contains { instruction in
            guard case .jumpIfNotNull = instruction else { return false }
            return true
        })

        let shared = fixture.makeShared()
        _ = fixture.driver.controlFlowLowerer.lowerForDestructuringExpr(
            forExprID,
            names: [fixture.interner.intern("item")],
            iterableExpr: iterableExpr,
            bodyExpr: bodyExpr,
            syntax: .parentheses,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &emitted.instructions
        )

        let whenStart = emitted.instructions.count
        let labelBeforeWhen = fixture.driver.ctx.makeLoopLabel()
        _ = fixture.driver.controlFlowLowerer.lowerWhenExpr(
            whenExprID,
            subject: nil,
            branches: branches,
            elseExpr: bodyExpr,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &emitted.instructions
        )

        // The end label is allocated first, both next-branch labels before
        // the multi-condition body label; emission order is different.
        let whenLabels = emitted.instructions.dropFirst(whenStart).compactMap { instruction -> Int32? in
            if case let .label(label) = instruction { return label }
            return nil
        }
        #expect(whenLabels == [
            labelBeforeWhen + 4, labelBeforeWhen + 2,
            labelBeforeWhen + 3, labelBeforeWhen + 1,
        ])

        #expect(emitted.instructions.contains { instruction in
            if case .label = instruction { return true }
            return false
        })
        #expect(emitted.instructions.contains { instruction in
            if case .call = instruction { return true }
            return false
        })

        lowered.instructions.append(.nop)
    }

    @Test func testLegacyFloatingModWidensOnlyTheFloatOperandInMixedPrecision() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let float = fixture.types.floatType
        let double = fixture.types.doubleType
        let custom = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["example", "mod"])
        let callee = fixture.interner.intern("mod")
        let cases: [(TypeID, TypeID, SymbolID?, Bool)] = [
            (float, float, nil, true), (float, double, nil, true),
            (double, float, nil, true), (double, double, nil, true),
            (fixture.types.stringType, float, nil, false), (float, double, custom, false),
        ]
        var selectorByWidth: [TypeID: InternedString] = [:]
        var conversionSelector: InternedString?
        for (lhsType, rhsType, chosen, shouldLower) in cases {
            let lhsExpr = appendTypedExpr(.nameRef(fixture.interner.intern("lhs"), makeRange()),
                                          type: lhsType, fixture: fixture)
            let rhsExpr = appendTypedExpr(.nameRef(fixture.interner.intern("rhs"), makeRange()),
                                          type: rhsType, fixture: fixture)
            let args = [CallArgument(expr: rhsExpr)]
            let type = lhsType == double || rhsType == double ? double : float
            let expr = appendTypedExpr(.memberCall(receiver: lhsExpr, callee: callee, typeArgs: [], args: args, range: makeRange()),
                                       type: type, fixture: fixture)
            let lhs = fixture.kirArena.appendTemporary(type: lhsType)
            let rhs = fixture.kirArena.appendTemporary(type: rhsType)
            let result = fixture.kirArena.appendTemporary(type: type)
            let before = fixture.kirArena.expressions.count
            var instructions: [KIRInstruction] = []
            let lowered = fixture.driver.callLowerer.lowerLegacyPrimitiveMemberOperatorCall(
                expr, receiverExpr: lhsExpr, calleeName: callee, calleeNameStr: "mod", args: args,
                ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
                chosenCalleeForArgumentAdaptation: chosen, requireNonNullableReceiverForConstFold: false,
                loweredReceiverID: lhs, loweredArgIDs: [rhs], result: result, instructions: &instructions
            )
            if !shouldLower {
                #expect(lowered == nil)
                #expect(instructions.isEmpty)
                #expect(fixture.kirArena.expressions.count == before)
                continue
            }
            #expect(lowered == result)
            let calls = kirCalls(in: instructions)
            let mixed = lhsType != rhsType
            try #require(calls.count == (mixed ? 2 : 1))
            let final = try #require(calls.last)
            #expect(final.result == result)
            #expect(calls.allSatisfy { !$0.canThrow })
            if let prior = selectorByWidth[type] { #expect(final.callee == prior) }
            selectorByWidth[type] = final.callee
            if mixed {
                let conversion = calls[0]
                let converted = try #require(conversion.result)
                #expect(fixture.kirArena.expr(converted) == .temporary(Int32(before)))
                #expect(fixture.kirArena.exprType(converted) == double)
                #expect(conversion.arguments == [lhsType == float ? lhs : rhs])
                #expect(final.arguments == (lhsType == float ? [converted, rhs] : [lhs, converted]))
                if let prior = conversionSelector { #expect(conversion.callee == prior) }
                conversionSelector = conversion.callee
            } else {
                #expect(final.arguments == [lhs, rhs])
            }
            #expect(fixture.kirArena.expressions.count == before + (mixed ? 1 : 0))
        }
        #expect(Set(selectorByWidth.values).count == 2)
        let conversion = try #require(conversionSelector)
        #expect(!selectorByWidth.values.contains(conversion))
    }

    @Test func testCallLowererLowersClassNameMemberValuesAsDirectSymbolRefs() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()

        let colorSym = defineSemanticSymbol(in: fixture, kind: .enumClass, fqName: ["Color"])
        let colorType = fixture.types.make(
            .classType(ClassType(classSymbol: colorSym, args: [], nullability: .nonNull))
        )
        let redSym = defineSemanticSymbol(in: fixture, kind: .field, fqName: ["Color", "Red"])
        fixture.symbols.setPropertyType(colorType, for: redSym)

        let colorRef = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("Color"), range))
        fixture.bindings.bindIdentifier(colorRef, symbol: colorSym)
        fixture.bindings.bindExprType(colorRef, type: colorType)

        let redAccess = fixture.astArena.appendExpr(.memberCall(
            receiver: colorRef,
            callee: fixture.interner.intern("Red"),
            typeArgs: [],
            args: [],
            range: range
        ))
        fixture.bindings.bindIdentifier(redAccess, symbol: redSym)
        fixture.bindings.bindExprType(redAccess, type: colorType)

        var enumInstructions: [KIRInstruction] = []
        _ = fixture.driver.lowerExpr(
            redAccess,
            ast: fixture.ast,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            propertyConstantInitializers: [:],
            instructions: &enumInstructions
        )
        #expect(enumInstructions.contains { instruction in
            if case let .constValue(_, .symbolRef(symbol)) = instruction {
                return symbol == redSym
            }
            return false
        })
        #expect(!(enumInstructions.contains { instruction in
            if case .call = instruction {
                return true
            }
            return false
        }))

        let exprSym = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Expr"])
        let exprType = fixture.types.make(
            .classType(ClassType(classSymbol: exprSym, args: [], nullability: .nonNull))
        )
        let nestedObjectSym = defineSemanticSymbol(in: fixture, kind: .object, fqName: ["Expr", "A"])
        fixture.symbols.setParentSymbol(exprSym, for: nestedObjectSym)
        let nestedObjectType = fixture.types.make(
            .classType(ClassType(classSymbol: nestedObjectSym, args: [], nullability: .nonNull))
        )

        let exprRef = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("Expr"), range))
        fixture.bindings.bindIdentifier(exprRef, symbol: exprSym)
        fixture.bindings.bindExprType(exprRef, type: exprType)

        let objectAccess = fixture.astArena.appendExpr(.memberCall(
            receiver: exprRef,
            callee: fixture.interner.intern("A"),
            typeArgs: [],
            args: [],
            range: range
        ))
        fixture.bindings.bindIdentifier(objectAccess, symbol: nestedObjectSym)
        fixture.bindings.bindExprType(objectAccess, type: nestedObjectType)

        var objectInstructions: [KIRInstruction] = []
        _ = fixture.driver.lowerExpr(
            objectAccess,
            ast: fixture.ast,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            propertyConstantInitializers: [:],
            instructions: &objectInstructions
        )
        #expect(objectInstructions.contains { instruction in
            if case let .constValue(_, .symbolRef(symbol)) = instruction {
                return symbol == nestedObjectSym
            }
            return false
        })
        #expect(!(objectInstructions.contains { instruction in
            if case .call = instruction {
                return true
            }
            return false
        }))
    }
}
#endif
