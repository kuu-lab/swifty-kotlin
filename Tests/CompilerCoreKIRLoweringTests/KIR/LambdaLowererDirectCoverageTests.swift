#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LambdaLowererDirectCoverageTests {
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)], [false, true])
    func resolvedArgumentOperandsRetainFreezeAndAllowancePolicy(
        mode: (Bool, Bool), savedAllowance: Bool
    ) throws {
        let (freezesMutableOperands, laterMayMutate) = mode
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let localSymbol = defineSemanticSymbol(
            in: fixture, kind: .local, fqName: ["pkg", "mutableArgument"], flags: [.mutable]
        )
        let local = fixture.kirArena.appendExpr(.symbolRef(localSymbol), type: fixture.types.intType)
        fixture.driver.ctx.setLocalValue(local, for: localSymbol)
        fixture.driver.ctx.setLocalDeclaredType(fixture.types.intType, for: localSymbol)
        let first = appendTypedExpr(
            .nameRef(fixture.interner.intern("mutableArgument"), range),
            type: fixture.types.intType, fixture: fixture
        )
        fixture.bindings.bindIdentifier(first, symbol: localSymbol)
        let literal = appendTypedExpr(.intLiteral(7, range), type: fixture.types.intType, fixture: fixture)
        // A block is conservatively considered effectful, even when its trailing value is a literal.
        let later = laterMayMutate ? appendTypedExpr(
            .blockExpr(statements: [], trailingExpr: literal, range: range),
            type: fixture.types.intType, fixture: fixture
        ) : literal
        fixture.driver.ctx.pendingLambdaNonLocalReturnAllowance = savedAllowance
        var instructions: [KIRInstruction] = []

        let arguments = fixture.driver.callLowerer.lowerResolvedArgumentOperands(
            [CallArgument(expr: first), CallArgument(expr: later)],
            callBinding: nil, chosen: nil, freezesMutableOperands: freezesMutableOperands,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            propertyConstantInitializers: [:], instructions: &instructions
        )
        try #require(arguments.count == 2)
        #expect(fixture.driver.ctx.pendingLambdaNonLocalReturnAllowance == savedAllowance)
        #expect(fixture.kirArena.expr(arguments[1]) == .intLiteral(7))
        if freezesMutableOperands && laterMayMutate {
            #expect(arguments[0] != local)
            let copyIndex = try #require(instructions.firstIndex(of: .copy(from: local, to: arguments[0])))
            let literalIndex = try #require(instructions.firstIndex(of: .constValue(result: arguments[1], value: .intLiteral(7))))
            #expect(copyIndex < literalIndex)
        } else {
            #expect(arguments[0] == local)
            #expect(!instructions.contains { instruction in
                if case let .copy(from, _) = instruction { return from == local }
                return false
            })
        }
    }

    // Arity stays within the kk_function_create_N family (receiver included).
    @Test(arguments: [0, 1, 2, 5], [false, true])
    func nonCapturingLambdaIsMaterializedIntoFunctionValueBox(
        parameterCount: Int, hasReceiver: Bool
    ) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let body = appendTypedExpr(.intLiteral(42, range), type: fixture.types.intType, fixture: fixture)
        let functionType = fixture.types.make(.functionType(FunctionType(
            receiver: hasReceiver ? fixture.types.anyType : nil,
            params: Array(repeating: fixture.types.anyType, count: parameterCount),
            returnType: fixture.types.intType
        )))
        let lambda = appendTypedExpr(
            .lambdaLiteral(params: [], body: body, label: nil, range: range),
            type: functionType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let callable = fixture.driver.lambdaLowerer.lowerLambdaLiteralExpr(
            lambda, params: [], bodyExpr: body,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, propertyConstantInitializers: [:],
            instructions: &instructions
        )
        // Since #12358 every function-typed non-capturing lambda escapes as its
        // function-value box, so later erased storage keeps the same object.
        let creations = kirFunctionCreationCalls(in: instructions, interner: fixture.interner)
        #expect(creations.count == 1, "\(instructions)")
        #expect(creations.first?.result == callable)
        #expect(fixture.driver.ctx.callableValueInfo(for: callable)?.isFunctionValueBox == true)
        #expect(kirCalls(to: .functionTagArity, in: instructions, interner: fixture.interner).isEmpty)
        let lambdaSymbol = fixture.driver.ctx.syntheticLambdaSymbol(for: lambda)
        let loweredLambda = try #require(fixture.kirArena.declarations.compactMap { decl -> KIRFunction? in
            guard case let .function(function) = decl, function.symbol == lambdaSymbol else { return nil }
            return function
        }.first)
        #expect(loweredLambda.params.map(\.type) == Array(
            repeating: fixture.types.anyType, count: parameterCount + (hasReceiver ? 1 : 0)
        ))
    }

    @Test
    func suspendLambdaRegistersSuspendFunctionTypePayload() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let body = appendTypedExpr(.intLiteral(42, range), type: fixture.types.intType, fixture: fixture)
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [],
            returnType: fixture.types.intType,
            isSuspend: true,
            nullability: .nonNull
        )))
        let lambda = appendTypedExpr(
            .lambdaLiteral(params: [], body: body, label: nil, range: range),
            type: functionType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        _ = fixture.driver.lambdaLowerer.lowerLambdaLiteralExpr(
            lambda, params: [], bodyExpr: body,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, propertyConstantInitializers: [:],
            instructions: &instructions
        )
        let tag = try #require(kirCalls(
            to: .functionTagArity,
            in: instructions,
            interner: fixture.interner
        ).first)
        #expect(fixture.kirArena.expr(tag.arguments[1]) == .intLiteral(0x100))
        #expect(tag.result == nil)
        #expect(!tag.canThrow)
    }

    @Test(arguments: [false, true], [nil, false, true] as [Bool?])
    func capturingLambdaRespectsInlineParameters(
        allowsNonLocalReturn: Bool, importedParameterAllowsNonLocalReturn: Bool?
    ) {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let capturedSymbol = defineSemanticSymbol(
            in: fixture, kind: .valueParameter, fqName: ["pkg", "captured"]
        )
        let captured = fixture.kirArena.appendExpr(.intLiteral(7), type: fixture.types.intType)
        fixture.driver.ctx.setLocalValue(captured, for: capturedSymbol)
        let body = appendTypedExpr(
            .nameRef(fixture.interner.intern("captured"), range),
            type: fixture.types.intType, fixture: fixture
        )
        fixture.bindings.bindIdentifier(body, symbol: capturedSymbol)
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.intType,
            isSuspend: false, nullability: .nonNull
        )))
        let lambda = appendTypedExpr(
            .lambdaLiteral(params: [], body: body, label: nil, range: range),
            type: functionType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let callable = fixture.driver.lambdaLowerer.lowerLambdaLiteralExpr(
            lambda, params: [], bodyExpr: body, allowsNonLocalReturn: allowsNonLocalReturn,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, propertyConstantInitializers: [:],
            instructions: &instructions
        )
        let createsFunctionObject = !kirFunctionCreationCalls(in: instructions, interner: fixture.interner).isEmpty
        #expect(createsFunctionObject == !allowsNonLocalReturn)
        if allowsNonLocalReturn {
            #expect(fixture.driver.ctx.callableValueInfo(for: callable)?.captureArguments == [captured])
            let lambdaSymbol = fixture.driver.ctx.syntheticLambdaSymbol(for: lambda)
            let capturedParamTypes = fixture.kirArena.declarations.compactMap { decl -> [TypeID]? in
                guard case let .function(function) = decl, function.symbol == lambdaSymbol else { return nil }
                return function.params.map(\.type)
            }
            #expect(capturedParamTypes == [[fixture.types.intType]])
            let importedInline = defineSemanticSymbol(
                in: fixture, kind: .function, fqName: ["pkg", "importedInline"],
                flags: [.inlineFunction, .importedLibrary]
            )
            fixture.symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [functionType], returnType: fixture.types.intType,
                valueParameterAllowsNonLocalReturn: importedParameterAllowsNonLocalReturn.map { [$0] } ?? []
            ), for: importedInline)
            if importedParameterAllowsNonLocalReturn == true {
                // #11003/#11142 keep the raw callable only when the imported
                // inline callee has a body available for cross-module expansion.
                fixture.sema.importedInlineFunctions.markPendingBody(for: importedInline)
            }
            var arguments = [callable]
            let instructionCount = instructions.count
            fixture.driver.callLowerer.materializeSourceBackedFunctionValueArguments(
                chosenCallee: importedInline, sourceArgExprs: [lambda],
                sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
                instructions: &instructions, arguments: &arguments
            )
            if importedParameterAllowsNonLocalReturn == true {
                // Explicit inline metadata preserves the raw callable; positional
                // captures remain available to the cross-module inline expansion.
                #expect(arguments == [callable])
                #expect(instructions.count == instructionCount)
                let info = fixture.driver.ctx.callableValueInfo(for: callable)
                #expect(info?.captureArguments == [captured])
                #expect(info.flatMap { fixture.kirArena.lambdaCaptureArgsBySymbol[$0.symbol] } == [captured])
            } else {
                // Unknown or escaping parameter metadata needs a function object
                // to carry the environment across the imported call boundary.
                #expect(arguments != [callable])
                #expect(instructions.count > instructionCount)
            }
        }
    }

    /// KUU-3818: an `inline` member reached through virtual dispatch is never
    /// inlined, so a capturing lambda argument must still be materialized to
    /// the boxed `kk_function_create_N` ABI. `callDispatchesVirtually` forces
    /// the raw-symbolRef fast path off for exactly that call shape.
    @Test
    func capturingLambdaMaterializesForVirtuallyDispatchedInlineCallee() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let capturedSymbol = defineSemanticSymbol(
            in: fixture, kind: .valueParameter, fqName: ["pkg", "captured"]
        )
        let captured = fixture.kirArena.appendExpr(.intLiteral(7), type: fixture.types.intType)
        fixture.driver.ctx.setLocalValue(captured, for: capturedSymbol)
        let body = appendTypedExpr(
            .nameRef(fixture.interner.intern("captured"), range),
            type: fixture.types.intType, fixture: fixture
        )
        fixture.bindings.bindIdentifier(body, symbol: capturedSymbol)
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.intType,
            isSuspend: false, nullability: .nonNull
        )))
        let lambda = appendTypedExpr(
            .lambdaLiteral(params: [], body: body, label: nil, range: range),
            type: functionType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let callable = fixture.driver.lambdaLowerer.lowerLambdaLiteralExpr(
            lambda, params: [], bodyExpr: body, allowsNonLocalReturn: true,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, propertyConstantInitializers: [:],
            instructions: &instructions
        )
        let inlineMember = defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["pkg", "Owner", "applyL"],
            flags: [.inlineFunction]
        )
        fixture.symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [functionType], returnType: fixture.types.intType,
            valueParameterAllowsNonLocalReturn: [true]
        ), for: inlineMember)

        // Sanity: without the flag the raw callable survives for inlining.
        var inlinedArguments = [callable]
        var inlinedInstructions = instructions
        let baseCount = inlinedInstructions.count
        fixture.driver.callLowerer.materializeSourceBackedFunctionValueArguments(
            chosenCallee: inlineMember, sourceArgExprs: [lambda],
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            instructions: &inlinedInstructions, arguments: &inlinedArguments
        )
        #expect(inlinedArguments == [callable])
        #expect(inlinedInstructions.count == baseCount)

        // With virtual dispatch the argument must be materialized — the callee
        // is a real function whose `kk_function_invoke` drives the boxed ABI.
        var virtualArguments = [callable]
        var virtualInstructions = instructions
        fixture.driver.callLowerer.materializeSourceBackedFunctionValueArguments(
            chosenCallee: inlineMember, sourceArgExprs: [lambda],
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            instructions: &virtualInstructions, arguments: &virtualArguments,
            callDispatchesVirtually: true
        )
        #expect(virtualArguments != [callable])
        #expect(!kirFunctionCreationCalls(in: virtualInstructions, interner: fixture.interner).isEmpty)
    }

    @Test func testLambdaLowererTraversesNestedExpressionsAndDetectsImplicitReceiver() {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let typeRefID = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("Int")], args: [], nullable: false)
        )

        let capturedSymbol = defineSemanticSymbol(
            in: fixture,
            kind: .valueParameter,
            fqName: ["pkg", "captured"]
        )

        func appendNameRef(_ name: String) -> ExprID {
            let id = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern(name), range))
            fixture.bindings.bindIdentifier(id, symbol: capturedSymbol)
            return id
        }

        let lhs = appendNameRef("lhs")
        let rhs = appendNameRef("rhs")
        let receiver = appendNameRef("receiver")
        let iterable = appendNameRef("iterable")
        let condition = appendNameRef("condition")
        let value = appendNameRef("value")

        let stringTemplate = fixture.astArena.appendExpr(
            .stringTemplate(parts: [.literal(fixture.interner.intern("prefix")), .expression(lhs)], range: range)
        )
        let callExpr = fixture.astArena.appendExpr(
            .call(callee: receiver, typeArgs: [], args: [CallArgument(expr: rhs)], range: range)
        )
        let memberCallExpr = fixture.astArena.appendExpr(
            .memberCall(
                receiver: receiver,
                callee: fixture.interner.intern("member"),
                typeArgs: [],
                args: [CallArgument(expr: value)],
                range: range
            )
        )
        let safeMemberCallExpr = fixture.astArena.appendExpr(
            .safeMemberCall(
                receiver: receiver,
                callee: fixture.interner.intern("safe"),
                typeArgs: [],
                args: [CallArgument(expr: value)],
                range: range
            )
        )
        let indexedAssignExpr = fixture.astArena.appendExpr(
            .indexedAssign(receiver: receiver, indices: [lhs, rhs], value: value, range: range)
        )
        let indexedAccessExpr = fixture.astArena.appendExpr(
            .indexedAccess(receiver: receiver, indices: [lhs], range: range)
        )
        let indexedCompoundExpr = fixture.astArena.appendExpr(
            .indexedCompoundAssign(op: .plusAssign, receiver: receiver, indices: [lhs], value: rhs, range: range)
        )
        let whenExpr = fixture.astArena.appendExpr(
            .whenExpr(
                subject: lhs,
                branches: [WhenBranch(conditions: [rhs], body: value, range: range)],
                elseExpr: receiver,
                range: range
            )
        )
        let ifExpr = fixture.astArena.appendExpr(
            .ifExpr(condition: condition, thenExpr: lhs, elseExpr: rhs, range: range)
        )
        let catchBody = fixture.astArena.appendExpr(.blockExpr(statements: [rhs], trailingExpr: nil, range: range))
        let tryExpr = fixture.astArena.appendExpr(
            .tryExpr(
                body: lhs,
                catchClauses: [CatchClause(
                    paramName: fixture.interner.intern("e"),
                    paramType: fixture.astArena.appendTypeRef(.named(path: [fixture.interner.intern("Int")], args: [], nullable: false)),
                    body: catchBody,
                    range: range
                )],
                finallyExpr: value,
                range: range
            )
        )
        let unaryExpr = fixture.astArena.appendExpr(.unaryExpr(op: .unaryMinus, operand: lhs, range: range))
        let isCheckExpr = fixture.astArena.appendExpr(.isCheck(expr: lhs, type: typeRefID, negated: false, range: range))
        let asCastExpr = fixture.astArena.appendExpr(.asCast(expr: lhs, type: typeRefID, isSafe: true, range: range))
        let nullAssertExpr = fixture.astArena.appendExpr(.nullAssert(expr: lhs, range: range))
        let throwExpr = fixture.astArena.appendExpr(.throwExpr(value: lhs, range: range))
        let lambdaExpr = fixture.astArena.appendExpr(
            .lambdaLiteral(params: [fixture.interner.intern("p")], body: rhs, label: nil, range: range)
        )
        let callableRefExpr = fixture.astArena.appendExpr(
            .callableRef(receiver: receiver, member: fixture.interner.intern("invoke"), range: range)
        )
        let localFunExpr = fixture.astArena.appendExpr(
            .localFunDecl(
                name: fixture.interner.intern("localFun"),
                valueParams: [],
                returnType: nil,
                body: .block([lhs], range),
                isSuspend: false,
                range: range
            )
        )
        let localFunUnitExpr = fixture.astArena.appendExpr(
            .localFunDecl(
                name: fixture.interner.intern("localUnit"),
                valueParams: [],
                returnType: nil,
                body: .unit,
                isSuspend: false,
                range: range
            )
        )
        let forExpr = fixture.astArena.appendExpr(
            .forExpr(loopVariable: nil, iterable: iterable, body: lhs, range: range)
        )
        let whileExpr = fixture.astArena.appendExpr(
            .whileExpr(condition: condition, body: rhs, range: range)
        )
        let doWhileExpr = fixture.astArena.appendExpr(
            .doWhileExpr(body: lhs, condition: condition, range: range)
        )
        let returnExpr = fixture.astArena.appendExpr(.returnExpr(value: lhs, range: range))
        let inExpr = fixture.astArena.appendExpr(.inExpr(lhs: lhs, rhs: rhs, range: range))
        let notInExpr = fixture.astArena.appendExpr(.notInExpr(lhs: lhs, rhs: rhs, range: range))
        let destructuringExpr = fixture.astArena.appendExpr(
            .destructuringDecl(names: [fixture.interner.intern("a"), fixture.interner.intern("b")], isMutable: false, initializer: lhs, range: range)
        )
        let forDestructuringExpr = fixture.astArena.appendExpr(
            .forDestructuringExpr(
                names: [fixture.interner.intern("a")], iterable: iterable, body: rhs,
                syntax: .parentheses, range: range
            )
        )
        let memberAssignExpr = fixture.astArena.appendExpr(
            .memberAssign(receiver: receiver, callee: fixture.interner.intern("prop"), value: value, range: range)
        )
        let blockWithReceiverRefs = fixture.astArena.appendExpr(
            .blockExpr(
                statements: [
                    stringTemplate,
                    forExpr,
                    whileExpr,
                    doWhileExpr,
                    callExpr,
                    memberCallExpr,
                    safeMemberCallExpr,
                    indexedAssignExpr,
                    indexedAccessExpr,
                    indexedCompoundExpr,
                    whenExpr,
                    ifExpr,
                    tryExpr,
                    unaryExpr,
                    isCheckExpr,
                    asCastExpr,
                    nullAssertExpr,
                    throwExpr,
                    lambdaExpr,
                    callableRefExpr,
                    localFunExpr,
                    localFunUnitExpr,
                    returnExpr,
                    inExpr,
                    notInExpr,
                    destructuringExpr,
                    forDestructuringExpr,
                    memberAssignExpr,
                    fixture.astArena.appendExpr(.thisRef(label: nil, range)),
                    fixture.astArena.appendExpr(.superRef(interfaceQualifier: nil, label: nil, range)),
                ],
                trailingExpr: rhs,
                range: range
            )
        )

        var referenced: [SymbolID] = []
        var seen: Set<SymbolID> = []
        fixture.driver.lambdaLowerer.collectBoundIdentifierSymbols(
            in: blockWithReceiverRefs,
            ast: fixture.ast,
            sema: fixture.sema,
            referenced: &referenced,
            seen: &seen
        )

        #expect(referenced.contains(capturedSymbol))
        #expect(Set(referenced) == [capturedSymbol])

        #expect(
            fixture.driver.lambdaLowerer.containsImplicitReceiverReference(in: blockWithReceiverRefs, ast: fixture.ast)
        )

        let onlyLiteral = fixture.astArena.appendExpr(.intLiteral(1, range))
        #expect(
            !(fixture.driver.lambdaLowerer.containsImplicitReceiverReference(in: onlyLiteral, ast: fixture.ast))
        )
    }

    @Test func testLambdaLowererCaptureHelpersCoverBranchPaths() {
        let fixture = makeKIRDirectLoweringFixture()

        let localSymbol = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["pkg", "local"])
        let parameterSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["pkg", "param"])
        let classSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "Nominal"])

        let localExpr = fixture.kirArena.appendExpr(.temporary(0), type: fixture.types.anyType)
        fixture.driver.ctx.localValuesBySymbol[localSymbol] = localExpr

        let receiverExpr = fixture.kirArena.appendExpr(.temporary(1), type: fixture.types.anyType)
        fixture.driver.ctx.currentImplicitReceiverSymbol = classSymbol
        fixture.driver.ctx.currentImplicitReceiverExprID = receiverExpr

        let lambdaExprID = ExprID(rawValue: 44)
        let syntheticParamSymbol = fixture.driver.lambdaLowerer.syntheticLambdaParamSymbol(
            lambdaExprID: lambdaExprID,
            paramIndex: 0
        )

        #expect(
            !(fixture.driver.lambdaLowerer.canCaptureSymbolForLambda(
                syntheticParamSymbol,
                lambdaExprID: lambdaExprID,
                lambdaParamCount: 1,
                sema: fixture.sema
            ))
        )
        #expect(
            fixture.driver.lambdaLowerer.canCaptureSymbolForLambda(
                localSymbol,
                lambdaExprID: lambdaExprID,
                lambdaParamCount: 0,
                sema: fixture.sema
            )
        )
        #expect(
            fixture.driver.lambdaLowerer.canCaptureSymbolForLambda(
                classSymbol,
                lambdaExprID: lambdaExprID,
                lambdaParamCount: 0,
                sema: fixture.sema
            )
        )
        #expect(
            !(fixture.driver.lambdaLowerer.canCaptureSymbolForLambda(
                SymbolID(rawValue: 9999),
                lambdaExprID: lambdaExprID,
                lambdaParamCount: 0,
                sema: fixture.sema
            ))
        )
        // #10599: a value parameter with no bound local value is not capturable.
        #expect(
            !(fixture.driver.lambdaLowerer.canCaptureSymbolForLambda(
                parameterSymbol,
                lambdaExprID: lambdaExprID,
                lambdaParamCount: 0,
                sema: fixture.sema
            ))
        )

        var emit = KIRLoweringEmitContext()
        let captured = fixture.driver.lambdaLowerer.captureValueExpr(
            for: localSymbol,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            emit: &emit
        )
        #expect(captured == localExpr)

        let unique = fixture.driver.lambdaLowerer.uniqueSymbolsPreservingOrder([
            localSymbol,
            parameterSymbol,
            localSymbol,
            parameterSymbol,
        ])
        #expect(unique == [localSymbol, parameterSymbol])

        let receiverCaptured = fixture.driver.lambdaLowerer.captureValueExpr(
            for: classSymbol,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            emit: &emit
        )
        #expect(receiverCaptured == receiverExpr)

        let unboundParameter = fixture.driver.lambdaLowerer.captureValueExpr(
            for: parameterSymbol,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            emit: &emit
        )
        #expect(unboundParameter == nil)
        #expect(emit.instructions.isEmpty)

        // A captured mutable local still emits its capture-cell initialization.
        let mutableSymbol = defineSemanticSymbol(
            in: fixture, kind: .local, fqName: ["pkg", "mutableLocal"], flags: [.mutable]
        )
        let mutableExpr = fixture.kirArena.appendExpr(.temporary(2), type: fixture.types.anyType)
        fixture.driver.ctx.localValuesBySymbol[mutableSymbol] = mutableExpr
        let mutableCaptured = fixture.driver.lambdaLowerer.captureValueExpr(
            for: mutableSymbol,
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            emit: &emit
        )
        #expect(mutableCaptured != nil)
        #expect(!emit.instructions.isEmpty)

        let nonCapturable = fixture.driver.lambdaLowerer.captureValueExpr(
            for: SymbolID(rawValue: 7777),
            sema: fixture.sema,
            arena: fixture.kirArena,
            interner: fixture.interner,
            emit: &emit
        )
        #expect(nonCapturable == nil)
    }

    /// KUU-4158: `Nothing?` is inhabited by `null` — unlike `Unit`/non-null
    /// `Nothing` it must not collapse the adapter to `returnUnit`, which would
    /// hand the caller the Unit zero word (observed as `0` instead of `null`
    /// through the erased `FunctionN.invoke` ABI).
    @Test
    func nothingNullableLambdaAdapterReturnsCallResult() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let nothingNullableType = fixture.types.makeNullable(fixture.types.nothingType)
        let body = appendTypedExpr(.nullLiteral(range), type: nothingNullableType, fixture: fixture)
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: nothingNullableType
        )))
        let lambda = appendTypedExpr(
            .lambdaLiteral(params: [], body: body, label: nil, range: range),
            type: functionType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        _ = fixture.driver.lambdaLowerer.lowerLambdaLiteralExpr(
            lambda, params: [], bodyExpr: body,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, propertyConstantInitializers: [:],
            instructions: &instructions
        )
        let functions = fixture.driver.ctx.drainGeneratedCallableDecls().compactMap { id -> KIRFunction? in
            guard case let .function(function)? = fixture.kirArena.decl(id) else { return nil }
            return function
        }
        let adapter = try #require(functions.first { function in
            fixture.interner.resolve(function.name).hasPrefix("kk_function_value_adapter_")
        })
        let terminator = adapter.body.last(where: { instruction in
            if case .returnValue = instruction { return true }
            if case .returnUnit = instruction { return true }
            return false
        })
        guard case .returnValue = terminator else {
            Issue.record(
                "expected .returnValue terminator for () -> Nothing? adapter, got \(String(describing: terminator)): \(adapter.body)"
            )
            return
        }
    }
}
#endif
