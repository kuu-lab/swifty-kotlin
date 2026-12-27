#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test func testDirectSharedAPICallForwardersAreReachable() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let intType = fixture.types.make(.primitive(.int, .nonNull))

        let receiver = appendTypedExpr(
            .nameRef(fixture.interner.intern("receiver"), range),
            type: fixture.types.anyType,
            fixture: fixture
        )
        let lhs = appendTypedExpr(.intLiteral(10, range), type: intType, fixture: fixture)
        let rhs = appendTypedExpr(.intLiteral(20, range), type: intType, fixture: fixture)
        let index = appendTypedExpr(.intLiteral(0, range), type: intType, fixture: fixture)
        let calleeExpr = appendTypedExpr(
            .nameRef(fixture.interner.intern("callee"), range),
            type: fixture.types.anyType,
            fixture: fixture
        )

        let binaryExpr = appendTypedExpr(
            .binary(op: .add, lhs: lhs, rhs: rhs, range: range),
            type: intType,
            fixture: fixture
        )
        let indexedAccessExpr = appendTypedExpr(
            .indexedAccess(receiver: receiver, indices: [index], range: range),
            type: fixture.types.anyType,
            fixture: fixture
        )
        let indexedAssignExpr = appendTypedExpr(
            .indexedAssign(receiver: receiver, indices: [index], value: rhs, range: range),
            type: fixture.types.unitType,
            fixture: fixture
        )
        let indexedCompoundExpr = appendTypedExpr(
            .indexedCompoundAssign(
                op: .plusAssign,
                receiver: receiver,
                indices: [index],
                value: rhs,
                range: range
            ),
            type: fixture.types.unitType,
            fixture: fixture
        )
        let callExpr = appendTypedExpr(
            .call(callee: calleeExpr, typeArgs: [], args: [CallArgument(expr: lhs)], range: range),
            type: fixture.types.anyType,
            fixture: fixture
        )
        let memberCallExpr = appendTypedExpr(
            .memberCall(
                receiver: receiver,
                callee: fixture.interner.intern("ping"),
                typeArgs: [],
                args: [CallArgument(expr: rhs)],
                range: range
            ),
            type: fixture.types.anyType,
            fixture: fixture
        )

        let shared = fixture.makeShared()
        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerBinaryExpr(
            binaryExpr,
            op: .add,
            lhs: lhs,
            rhs: rhs,
            shared: shared,
            emit: &emit
        )
        _ = fixture.driver.callLowerer.lowerIndexedAccessExpr(
            indexedAccessExpr,
            receiverExpr: receiver,
            indices: [index],
            shared: shared,
            emit: &emit
        )
        _ = fixture.driver.callLowerer.lowerIndexedAssignExpr(
            indexedAssignExpr,
            receiverExpr: receiver,
            indices: [index],
            valueExpr: rhs,
            shared: shared,
            emit: &emit
        )
        _ = fixture.driver.callLowerer.lowerIndexedCompoundAssignExpr(
            indexedCompoundExpr,
            receiverExpr: receiver,
            indices: [index],
            valueExpr: rhs,
            shared: shared,
            emit: &emit
        )
        _ = fixture.driver.callLowerer.lowerCallExpr(
            callExpr,
            calleeExpr: calleeExpr,
            args: [CallArgument(expr: lhs)],
            shared: shared,
            emit: &emit
        )
        _ = fixture.driver.callLowerer.lowerMemberCallExpr(
            memberCallExpr,
            receiverExpr: receiver,
            calleeName: fixture.interner.intern("ping"),
            args: [CallArgument(expr: rhs)],
            shared: shared,
            emit: &emit
        )

        #expect(!(emit.instructions.isEmpty))
    }

    @Test func testDirectControlFlowEntryPointsEmitInstructions() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let boolType = fixture.types.make(.primitive(.boolean, .nonNull))
        let intType = fixture.types.make(.primitive(.int, .nonNull))

        let iterable = appendTypedExpr(
            .nameRef(fixture.interner.intern("items"), range),
            type: fixture.types.anyType,
            fixture: fixture
        )
        let condition = appendTypedExpr(.boolLiteral(true, range), type: boolType, fixture: fixture)
        let bodyValue = appendTypedExpr(.intLiteral(1, range), type: intType, fixture: fixture)
        let elseValue = appendTypedExpr(.intLiteral(2, range), type: intType, fixture: fixture)
        let catchBody = appendTypedExpr(.intLiteral(0, range), type: intType, fixture: fixture)

        let forExpr = appendTypedExpr(
            .forExpr(loopVariable: nil, iterable: iterable, body: bodyValue, range: range),
            type: fixture.types.unitType,
            fixture: fixture
        )
        let whileExpr = appendTypedExpr(
            .whileExpr(condition: condition, body: bodyValue, range: range),
            type: fixture.types.unitType,
            fixture: fixture
        )
        let doWhileExpr = appendTypedExpr(
            .doWhileExpr(body: bodyValue, condition: condition, range: range),
            type: fixture.types.unitType,
            fixture: fixture
        )
        let ifExpr = appendTypedExpr(
            .ifExpr(condition: condition, thenExpr: bodyValue, elseExpr: elseValue, range: range),
            type: intType,
            fixture: fixture
        )
        let catchParamType = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("Any")], args: [], nullable: false)
        )
        let catchClause = CatchClause(
            paramName: fixture.interner.intern("e"),
            paramType: catchParamType,
            body: catchBody,
            range: range
        )
        let tryExpr = appendTypedExpr(
            .tryExpr(body: bodyValue, catchClauses: [catchClause], finallyExpr: nil, range: range),
            type: intType,
            fixture: fixture
        )

        let shared = fixture.makeShared()
        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.controlFlowLowerer.lowerForExpr(
            forExpr,
            iterableExpr: iterable,
            bodyExpr: bodyValue,
            label: nil,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &emit.instructions
        )
        _ = fixture.driver.controlFlowLowerer.lowerWhileExpr(
            whileExpr,
            conditionExpr: condition,
            bodyExpr: bodyValue,
            label: nil,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &emit.instructions
        )
        _ = fixture.driver.controlFlowLowerer.lowerDoWhileExpr(
            doWhileExpr,
            bodyExpr: bodyValue,
            conditionExpr: condition,
            label: nil,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &emit.instructions
        )
        _ = fixture.driver.controlFlowLowerer.lowerIfExpr(
            ifExpr,
            condition: condition,
            thenExpr: bodyValue,
            elseExpr: elseValue,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &emit.instructions
        )
        _ = fixture.driver.controlFlowLowerer.lowerTryExpr(
            tryExpr,
            bodyExpr: bodyValue,
            catchClauses: [catchClause],
            finallyExpr: nil,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &emit.instructions
        )

        #expect(emit.instructions.contains { instruction in
            if case .label = instruction { return true }
            return false
        })
    }

    @Test func testDirectMemberCallWithInvokeOperatorRoutesToInvokeCallee() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let intType = fixture.types.make(.primitive(.int, .nonNull))

        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "Invoker"])
        let invoke = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "Invoker", "call"])
        let valueParam = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["pkg", "Invoker", "call", "x"])
        let ownerType = fixture.types.make(
            .classType(
                ClassType(
                    classSymbol: owner,
                    args: [],
                    nullability: .nonNull
                )
            )
        )
        fixture.symbols.setParentSymbol(owner, for: invoke)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: ownerType,
                parameterTypes: [intType],
                returnType: intType,
                valueParameterSymbols: [valueParam],
                valueParameterHasDefaultValues: [false],
                valueParameterIsVararg: [false]
            ),
            for: invoke
        )

        let receiver = appendTypedExpr(
            .nameRef(fixture.interner.intern("obj"), range),
            type: ownerType,
            fixture: fixture
        )
        let argExpr = appendTypedExpr(.intLiteral(3, range), type: intType, fixture: fixture)
        let args = [CallArgument(expr: argExpr)]
        let exprID = appendTypedExpr(
            .memberCall(
                receiver: receiver,
                callee: fixture.interner.intern("value"),
                typeArgs: [],
                args: args,
                range: range
            ),
            type: intType,
            fixture: fixture
        )
        fixture.bindings.bindCall(
            exprID,
            binding: CallBinding(
                chosenCallee: invoke,
                substitutedTypeArguments: [],
                parameterMapping: [0: 0]
            )
        )
        fixture.bindings.markInvokeOperatorCall(exprID)

        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerMemberCallExpr(
            exprID,
            receiverExpr: receiver,
            calleeName: fixture.interner.intern("value"),
            args: args,
            shared: fixture.makeShared(),
            emit: &emit
        )

        guard let callInstruction = emit.instructions.first(where: { instruction in
            if case .call = instruction { return true }
            return false
        }) else {
            Issue.record("Expected member invoke call instruction")
            return
        }
        guard case let .call(chosen, loweredCallee, _, _, _, _, _, _) = callInstruction else {
            Issue.record("Expected .call instruction")
            return
        }
        #expect(chosen == invoke)
        #expect(loweredCallee == KnownCompilerNames(interner: fixture.interner).invoke)
    }

    @Test func testDirectSafeMemberCallWithInvokeOperatorRoutesToInvokeCallee() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let intType = fixture.types.make(.primitive(.int, .nonNull))

        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "SafeInvoker"])
        let invoke = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "SafeInvoker", "call"])
        let valueParam = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["pkg", "SafeInvoker", "call", "x"])
        let ownerType = fixture.types.make(
            .classType(
                ClassType(
                    classSymbol: owner,
                    args: [],
                    nullability: .nonNull
                )
            )
        )
        fixture.symbols.setParentSymbol(owner, for: invoke)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: ownerType,
                parameterTypes: [intType],
                returnType: intType,
                valueParameterSymbols: [valueParam],
                valueParameterHasDefaultValues: [false],
                valueParameterIsVararg: [false]
            ),
            for: invoke
        )

        let receiver = appendTypedExpr(
            .nameRef(fixture.interner.intern("obj"), range),
            type: ownerType,
            fixture: fixture
        )
        let argExpr = appendTypedExpr(.intLiteral(9, range), type: intType, fixture: fixture)
        let args = [CallArgument(expr: argExpr)]
        let exprID = appendSafeMemberExpr(
            receiver: receiver,
            callee: fixture.interner.intern("value"),
            args: args,
            type: intType,
            fixture: fixture
        )
        fixture.bindings.bindCall(
            exprID,
            binding: CallBinding(
                chosenCallee: invoke,
                substitutedTypeArguments: [],
                parameterMapping: [0: 0]
            )
        )
        fixture.bindings.markInvokeOperatorCall(exprID)

        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerSafeMemberCallExpr(
            exprID,
            receiverExpr: receiver,
            calleeName: fixture.interner.intern("value"),
            args: args,
            shared: fixture.makeShared(),
            emit: &emit
        )

        guard let callInstruction = emit.instructions.first(where: { instruction in
            if case .call = instruction { return true }
            return false
        }) else {
            Issue.record("Expected safe member invoke call instruction")
            return
        }
        guard case let .call(chosen, loweredCallee, _, _, _, _, _, _) = callInstruction else {
            Issue.record("Expected .call instruction")
            return
        }
        #expect(chosen == invoke)
        #expect(loweredCallee == KnownCompilerNames(interner: fixture.interner).invoke)
    }

    @Test func testDirectMemberCallMutableMapPutAllFallsBackToRuntimeCallee() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let anyType = fixture.types.anyType
        let mutableMapSymbol = defineSemanticSymbol(
            in: fixture,
            kind: .interface,
            fqName: ["kotlin", "collections", "MutableMap"]
        )
        let mutableMapType = fixture.types.make(
            .classType(
                ClassType(
                    classSymbol: mutableMapSymbol,
                    args: [],
                    nullability: .nonNull
                )
            )
        )

        let receiver = appendTypedExpr(
            .nameRef(fixture.interner.intern("map"), range),
            type: mutableMapType,
            fixture: fixture
        )
        let argExpr = appendTypedExpr(
            .nameRef(fixture.interner.intern("other"), range),
            type: anyType,
            fixture: fixture
        )
        let args = [CallArgument(expr: argExpr)]
        let exprID = appendTypedExpr(
            .memberCall(
                receiver: receiver,
                callee: fixture.interner.intern("putAll"),
                typeArgs: [],
                args: args,
                range: range
            ),
            type: fixture.types.unitType,
            fixture: fixture
        )

        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerMemberCallExpr(
            exprID,
            receiverExpr: receiver,
            calleeName: fixture.interner.intern("putAll"),
            args: args,
            shared: fixture.makeShared(),
            emit: &emit
        )

        let callees = extractCallees(from: emit.instructions, interner: fixture.interner)
        #expect(callees.contains("putAll"))
    }

    @Test(arguments: [false, true])
    func unresolvedCallableThunksPreserveReturnShapeAndIgnoreHOFClosureParameter(hof: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let intType = fixture.types.intType
        let returns = [fixture.types.unitType, fixture.types.nothingType, fixture.types.nullableNothingType, intType]
        for returnType in returns {
            let callableType = fixture.types.make(.functionType(FunctionType(
                params: [intType], returnType: returnType, isSuspend: false, nullability: .nonNull
            )))
            let name = fixture.interner.intern("missing")
            let expression = appendTypedExpr(
                .callableRef(receiver: nil, member: name, range: makeRange()), type: callableType, fixture: fixture
            )
            if hof { fixture.bindings.markCollectionHOFLambdaExpr(expression) }
            var body = KIRLoweringEmitContext()
            _ = fixture.driver.lambdaLowerer.lowerCallableRefExpr(
                expression, receiverExpr: nil, memberName: name,
                shared: fixture.makeShared(), emit: &body
            )
            let symbol = fixture.driver.ctx.syntheticLambdaSymbol(for: expression)
            let thunk = try #require(fixture.kirArena.function(for: symbol))
            #expect(thunk.params.count == 1)
            #expect(thunk.params.first?.type == intType)
            #expect(thunk.returnType == returnType)
            #expect(!thunk.isSuspend && !thunk.isInline)
            if returnType == fixture.types.unitType || returnType == fixture.types.nothingType {
                #expect(thunk.body == [.beginBlock, .returnUnit, .endBlock])
            } else {
                try #require(thunk.body.count == 4)
                guard case let .constValue(result, value) = thunk.body[1] else {
                    Issue.record("missing fallback constant")
                    continue
                }
                #expect(value == (returnType == fixture.types.nullableNothingType ? .null : .intLiteral(0)))
                #expect(fixture.kirArena.exprType(result) == returnType)
                #expect(thunk.body == [.beginBlock, .constValue(result: result, value: value), .returnValue(result), .endBlock])
            }
        }
    }

    @Test(arguments: [false, true])
    func funInterfaceConstructorMissingSAMBindingDoesNotPublishPartialThunk(hof: Bool) {
        let fixture = makeKIRDirectLoweringFixture()
        let interfaceSymbol = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["Fixture"], flags: [.funInterface])
        let interfaceType = fixture.types.make(.classType(ClassType(
            classSymbol: interfaceSymbol, args: [], nullability: .nonNull
        )))
        let samFunction = FunctionType(params: [], returnType: fixture.types.intType)
        let samType = fixture.types.make(.functionType(samFunction))
        let callableType = fixture.types.make(.functionType(FunctionType(
            params: [samType], returnType: interfaceType
        )))
        let name = fixture.interner.intern("Fixture")
        let expression = appendTypedExpr(
            .callableRef(receiver: nil, member: name, range: makeRange()), type: callableType, fixture: fixture
        )
        if hof { fixture.bindings.markCollectionHOFLambdaExpr(expression) }
        let shared = fixture.makeShared()
        let previous = fixture.kirArena.appendTemporary()
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.lambdaLowerer.lowerFunInterfaceConstructorCallableReference(
            expression, memberName: name, interfaceSymbol: interfaceSymbol,
            interfaceType: interfaceType, samFunctionType: samFunction, boundType: callableType,
            ast: shared.ast, sema: shared.sema, arena: shared.arena,
            interner: shared.interner, instructions: &instructions
        )
        #expect(result == nil)
        #expect(instructions.isEmpty)
        #expect(fixture.kirArena.declarations.isEmpty)
        // Only the attempted value parameter expression was appended.
        let next = fixture.kirArena.appendTemporary()
        #expect(next.rawValue == previous.rawValue + 2)
    }

    @Test func testDirectSharedAPILambdaAndObjectForwardersAreReachable() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let intType = fixture.types.make(.primitive(.int, .nonNull))
        let functionType = fixture.types.make(
            .functionType(
                FunctionType(
                    params: [intType],
                    returnType: intType,
                    isSuspend: false,
                    nullability: .nonNull
                )
            )
        )

        let bodyExpr = appendTypedExpr(.intLiteral(7, range), type: intType, fixture: fixture)
        let lambdaExpr = appendTypedExpr(
            .lambdaLiteral(
                params: [fixture.interner.intern("x")],
                body: bodyExpr,
                range: range
            ),
            type: functionType,
            fixture: fixture
        )
        let callableRefExpr = appendTypedExpr(
            .callableRef(receiver: nil, member: fixture.interner.intern("missing"), range: range),
            type: functionType,
            fixture: fixture
        )
        let objectExpr = appendTypedExpr(
            .objectLiteral(superTypes: [], decl: nil, range: range),
            type: fixture.types.anyType,
            fixture: fixture
        )

        let shared = fixture.makeShared()
        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.lambdaLowerer.lowerLambdaLiteralExpr(
            lambdaExpr,
            params: [fixture.interner.intern("x")],
            bodyExpr: bodyExpr,
            shared: shared,
            emit: &emit
        )
        _ = fixture.driver.lambdaLowerer.lowerCallableRefExpr(
            callableRefExpr,
            receiverExpr: nil,
            memberName: fixture.interner.intern("missing"),
            shared: shared,
            emit: &emit
        )
        _ = fixture.driver.objectLiteralLowerer.lowerObjectLiteralExpr(
            objectExpr,
            superTypes: [],
            declID: nil,
            shared: shared,
            emit: &emit
        )

        #expect(!(fixture.kirArena.declarations.isEmpty))
    }
}
#endif
