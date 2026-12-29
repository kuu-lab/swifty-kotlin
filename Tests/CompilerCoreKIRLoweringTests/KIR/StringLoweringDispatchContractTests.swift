@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

#if canImport(Testing)
struct StringTemplateLoweringLeanTests {
    @Test func convertsEachPartBeforeEvaluatingTheNextAndConcatenatesLeftToRight() throws {
        let ctx = try kirContext(from: """
        fun first(value: String?): String? = value
        fun second(value: Double?): Double? = value
        fun render(text: String?, number: Double?): String = "a${first(text)}b${second(number)}c"
        fun renderMutable(flag: Boolean): String {
            var text = "a"
            return "$text${if (flag) { text = "b"; "c" } else "c"}"
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let literals = body.compactMap { instruction -> (String, KIRExprID)? in
            guard case let .constValue(id, .stringLiteral(text)) = instruction else { return nil }
            let string = ctx.interner.resolve(text)
            return string == "null" ? nil : (string, id)
        }
        try #require(literals.map(\.0) == ["a", "b", "c"])
        let firstCall = try #require(body.firstIndex { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "first"
        })
        let secondCall = try #require(body.firstIndex { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "second"
        })
        guard case let .call(_, _, _, firstResult?, _, _, _, _) = body[firstCall],
              case let .call(_, _, _, secondResult?, _, _, _, _) = body[secondCall] else {
            Issue.record("Both interpolations must produce a KIR value")
            return
        }
        try #require(firstCall < secondCall)
        #expect(body[(firstCall + 1)..<secondCall].contains {
            guard case let .jumpIfNotNull(value, _) = $0 else { return false }
            return value == firstResult
        })
        let firstCopies = body[(firstCall + 1)..<secondCall].compactMap { instruction -> KIRExprID? in
            guard case let .copy(from, to) = instruction, from == firstResult else { return nil }
            return to
        }
        let firstGuardResult = try #require(firstCopies.first)
        let stringifyCall = try #require(body.firstIndex { instruction in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction else { return false }
            return arguments.first == secondResult
        })
        try #require(secondCall < stringifyCall)
        #expect(body[(secondCall + 1)..<stringifyCall].contains {
            guard case let .jumpIfNotNull(value, _) = $0 else { return false }
            return value == secondResult
        })
        guard case let .call(_, _, _, stringifyResult?, _, _, _, _) = body[stringifyCall] else {
            Issue.record("String conversion must produce a KIR value")
            return
        }
        let secondCopies = body.dropFirst(stringifyCall + 1).compactMap { instruction -> KIRExprID? in
            guard case let .copy(from, to) = instruction, from == stringifyResult else { return nil }
            return to
        }
        let secondGuardResult = try #require(secondCopies.first)
        var accumulator = literals[0].1
        for part in [firstGuardResult, literals[1].1, secondGuardResult, literals[2].1] {
            let expectedArguments = [accumulator, part]
            accumulator = try #require(body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, _, arguments, result, _, _, _, _) = instruction,
                      arguments == expectedArguments else { return nil }
                return result
            }.first)
        }
        #expect(body.contains(.returnValue(accumulator)))

        let sema = try #require(ctx.sema)
        let mutableBody = try findKIRFunctionBody(named: "renderMutable", in: module, interner: ctx.interner)
        let concats = kirCalls(in: mutableBody).filter { call in
            call.symbol == nil && !call.canThrow && call.arguments.count == 2
                && call.arguments.allSatisfy { module.arena.exprType($0) == sema.types.stringType }
                && call.result.flatMap(module.arena.exprType) == sema.types.stringType
        }
        try #require(concats.count == 1)
        let concat = try #require(concats.first)
        let saved = concat.arguments[0]
        let snapshot = try #require(mutableBody[..<concat.index].lastIndex {
            if case let .copy(_, to) = $0 { return to == saved }
            return false
        })
        guard case let .copy(storage, _) = mutableBody[snapshot] else {
            Issue.record("Expected saved String operand")
            return
        }
        #expect(storage != saved)
        #expect(module.arena.exprType(storage) == sema.types.stringType)
        #expect(mutableBody[(snapshot + 1)..<concat.index].contains {
            if case let .copy(_, to) = $0 { return to == storage }
            return false
        })
    }

    @Test func binaryConcatNormalizesRightBeforeLeftAndKeepsArgumentOrder() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let nullableString = fixture.types.makeNullable(fixture.types.stringType)
        let leftSymbol = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["left"])
        let rightSymbol = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["right"])
        let leftValue = fixture.kirArena.appendTemporary(type: nullableString)
        let rightValue = fixture.kirArena.appendTemporary(type: nullableString)
        fixture.driver.ctx.setLocalValue(leftValue, for: leftSymbol)
        fixture.driver.ctx.setLocalValue(rightValue, for: rightSymbol)
        let lhs = appendTypedExpr(.nameRef(fixture.interner.intern("left"), range), type: nullableString, fixture: fixture)
        let rhs = appendTypedExpr(.nameRef(fixture.interner.intern("right"), range), type: nullableString, fixture: fixture)
        fixture.bindings.bindIdentifier(lhs, symbol: leftSymbol)
        fixture.bindings.bindIdentifier(rhs, symbol: rightSymbol)
        let expr = appendTypedExpr(
            .binary(op: .add, lhs: lhs, rhs: rhs, range: range),
            type: fixture.types.stringType, fixture: fixture
        )
        var body = KIRLoweringEmitContext()
        let result = fixture.driver.callLowerer.lowerBinaryExpr(
            expr, op: .add, lhs: lhs, rhs: rhs, shared: fixture.makeShared(), emit: &body
        )
        let checked = body.instructions.compactMap { instruction -> KIRExprID? in
            guard case let .jumpIfNotNull(value, _) = instruction else { return nil }
            return value
        }
        #expect(checked == [rightValue, leftValue])
        var conversions: [KIRExprID: KIRExprID] = [:]
        for instruction in body.instructions {
            if case let .copy(from, to) = instruction, from == leftValue || from == rightValue {
                conversions[from] = to
            }
        }
        let left = try #require(conversions[leftValue])
        let right = try #require(conversions[rightValue])
        let call = try #require(kirCalls(in: body.instructions).last)
        #expect(call.arguments == [left, right])
        #expect(call.result == result)
        #expect(!call.canThrow)
    }

    @Test func usesLoweredOperandTypeWhenSemaTypeIsMissing() throws {
        let source = """
        fun render(value: String): String = "${7}$value"
        """
        let original = try kirContext(from: source, includeStdlib: false)
        let missingType = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(missingType.ast)
        let sema = try #require(missingType.sema)
        let literals = ast.arena.exprs.compactMap { expr -> ExprID? in
            guard case let .stringTemplate(parts, _) = expr else { return nil }
            return parts.compactMap { part -> ExprID? in
                guard case let .expression(id) = part, case .intLiteral(7, _)? = ast.arena.expr(id) else { return nil }
                return id
            }.first
        }
        let literal = try #require(literals.first)
        #expect(sema.bindings.exprTypes[literal] == sema.types.intType)
        sema.bindings.removeExprBindings(literal)
        try BuildKIRPhase().run(missingType)

        let originalModule = try #require(original.kir)
        let missingTypeModule = try #require(missingType.kir)
        #expect(
            missingTypeModule.dump(interner: missingType.interner, symbols: sema.symbols)
                == originalModule.dump(interner: original.interner, symbols: original.sema?.symbols)
        )
    }

    @Test func runtimeNullableConversionKeepsGuardAndCallOrdering() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Renderable"])
        let method = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Renderable", "toString"])
        fixture.symbols.setParentSymbol(owner, for: method)
        let ownerType = fixture.types.make(
            .classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull))
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: ownerType, parameterTypes: [], returnType: fixture.types.stringType),
            for: method
        )
        let double = fixture.types.make(.primitive(.double, .nullable))
        let cases: [(TypeID, SymbolID?)] = [(fixture.types.makeNullable(ownerType), method), (double, nil)]
        for (type, expectedMethod) in cases {
            let value = fixture.kirArena.appendTemporary(type: type)
            let firstLabel = fixture.driver.ctx.nextLoopLabel
            var body: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.emitRuntimeStringConversion(
                valueID: value, valueType: type, sema: fixture.sema, arena: fixture.kirArena,
                interner: fixture.interner, instructions: &body
            )
            let jump = try #require(body.firstIndex {
                guard case let .jumpIfNotNull(checked, target) = $0 else { return false }
                return checked == value && target == firstLabel
            })
            try #require(jump > 0 && body.count == jump + 7)
            guard case let .constValue(nullText, .stringLiteral(text)) = body[jump - 1],
                  case let .copy(nullFrom, nullTo) = body[jump + 1],
                  case let .jump(end) = body[jump + 2],
                  case let .label(nonNull) = body[jump + 3],
                  case let .copy(innerFrom, innerTo) = body[jump + 5],
                  case let .label(last) = body[jump + 6]
            else {
                Issue.record("Expected nullable runtime conversion scaffold")
                continue
            }
            #expect(fixture.interner.resolve(text) == "null")
            #expect(nullFrom == nullText && nullTo == result)
            #expect(nonNull == firstLabel && end == firstLabel + 1 && last == end)
            let call = try #require(kirCalls(in: body).last)
            #expect(call.index == jump + 4)
            #expect(call.symbol == expectedMethod && call.arguments.first == value)
            #expect(call.result == innerFrom && innerTo == result && !call.canThrow)
            #expect(fixture.driver.ctx.nextLoopLabel == firstLabel + 2)
        }
        for name in ["map", "flatMap", "flatMapTo", "flatMapIndexed", "flatMapIndexedTo"] {
            #expect(CallLowerer.unresolvedCollectionMemberNames.contains(name))
        }
    }

    @Test func keepsFoldedLiteralsInternedAndReturnsSingleStringPartDirectly() throws {
        let ctx = try kirContext(from: #"""
        const val suffix = "b"
        fun folded(): String = "a$suffix"
        fun literal(): String = "ab"
        fun empty(): String = ""
        fun single(value: String): String = "$value"
        """#, includeStdlib: false)
        let module = try #require(ctx.kir)
        let bodies = try ["folded", "literal", "empty", "single"].map {
            try findKIRFunctionBody(named: $0, in: module, interner: ctx.interner)
        }
        for body in bodies {
            #expect(extractCallees(from: body, interner: ctx.interner).isEmpty)
        }
        let foldedSymbol = bodies[0].compactMap { instruction -> InternedString? in
            guard case let .constValue(_, .stringLiteral(symbol)) = instruction else { return nil }
            return symbol
        }.first
        let literalSymbol = bodies[1].compactMap { instruction -> InternedString? in
            guard case let .constValue(_, .stringLiteral(symbol)) = instruction else { return nil }
            return symbol
        }.first
        #expect(foldedSymbol == literalSymbol)
        #expect(bodies[0].contains {
            guard case let .constValue(_, .stringLiteral(symbol)) = $0 else { return false }
            return symbol == ctx.interner.intern("ab")
        })
        #expect(bodies[2].contains {
            guard case let .constValue(_, .stringLiteral(symbol)) = $0 else { return false }
            return symbol == ctx.interner.intern("")
        })
        #expect(bodies[3].contains { instruction in
            guard case let .returnValue(id) = instruction,
                  case .symbolRef? = module.arena.expr(id) else { return false }
            return true
        })
    }
}
#endif

@Suite
struct StringRuntimeDispatchTests {
    @Test
    func stringMemberCallsForwardArgumentsAndPreserveThrowingBehavior() throws {
        let context = try kirContext(from: """
        fun dispatchStringToDouble(text: String): Double = text.toDouble()
        fun dispatchStringToDoubleOrNull(text: String): Double? = text.toDoubleOrNull()
        fun dispatchStringMatchesRegex(text: String, pattern: Regex): Boolean = text.matches(pattern)
        """, includeStdlib: true)
        let module = try #require(context.kir)

        let cases: [(function: String, canThrow: Bool)] = [
            ("dispatchStringToDouble", true),
            ("dispatchStringToDoubleOrNull", false),
            ("dispatchStringMatchesRegex", false),
        ]
        for testCase in cases {
            let function = try findKIRFunction(named: testCase.function, in: module, interner: context.interner)
            let parameters = function.params.map { KIRExprKind.symbolRef($0.symbol) }
            let forwardingCalls = kirCalls(in: function.body).filter { call in
                call.arguments.compactMap(module.arena.expr) == parameters
            }
            let call = try #require(forwardingCalls.first, "Expected forwarding of the receiver and arguments")
            #expect(forwardingCalls.count == 1)
            #expect(call.canThrow == testCase.canThrow)
            let result = try #require(call.result)
            #expect(function.body.contains(.returnValue(result)))
        }
    }
}

@Suite
struct StringRuntimeCallShapeTests {
    @Test
    func stringRelationalOperatorsKeepCompareResultAndZeroComparison() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let stringType = fixture.types.stringType
        let nullableString = fixture.types.makeNullable(stringType)
        let compareTo = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["compareTo"])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: stringType, parameterTypes: [stringType], returnType: fixture.types.intType),
            for: compareTo
        )
        let cases: [(BinaryOp, KIRBinaryOp)] = [
            (.lessThan, .lessThan), (.lessOrEqual, .lessOrEqual),
            (.greaterThan, .greaterThan), (.greaterOrEqual, .greaterOrEqual),
        ]
        for type in [stringType, nullableString, fixture.types.intType] {
            let leftSymbol = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["left"])
            let rightSymbol = defineSemanticSymbol(in: fixture, kind: .local, fqName: ["right"])
            let leftValue = fixture.kirArena.appendTemporary(type: type)
            let rightValue = fixture.kirArena.appendTemporary(type: type)
            fixture.driver.ctx.setLocalValue(leftValue, for: leftSymbol)
            fixture.driver.ctx.setLocalValue(rightValue, for: rightSymbol)
            let lhs = appendTypedExpr(.nameRef(fixture.interner.intern("left"), range), type: type, fixture: fixture)
            let rhs = appendTypedExpr(.nameRef(fixture.interner.intern("right"), range), type: type, fixture: fixture)
            fixture.bindings.bindIdentifier(lhs, symbol: leftSymbol)
            fixture.bindings.bindIdentifier(rhs, symbol: rightSymbol)
            for (op, kirOp) in cases {
                for selected in (type == fixture.types.intType ? [false] : [false, true]) {
                    let expr = appendTypedExpr(
                        .binary(op: op, lhs: lhs, rhs: rhs, range: range),
                        type: fixture.types.booleanType, fixture: fixture
                    )
                    if selected {
                        fixture.bindings.bindCall(expr, binding: CallBinding(
                            chosenCallee: compareTo, substitutedTypeArguments: [], parameterMapping: [0: 0]
                        ))
                    }
                    var emit = KIRLoweringEmitContext()
                    let result = fixture.driver.callLowerer.lowerBinaryExpr(
                        expr, op: op, lhs: lhs, rhs: rhs, shared: fixture.makeShared(), emit: &emit
                    )
                    let calls = kirCalls(in: emit.instructions)
                    try #require(calls.count == 1)
                    let call = calls[0]
                    #expect(call.arguments == [leftValue, rightValue])
                    #expect(!call.canThrow)
                    if type == fixture.types.intType {
                        #expect(call.result == result)
                    } else {
                        let compared = try #require(call.result)
                        #expect(fixture.kirArena.exprType(compared) == fixture.types.intType)
                        let last = try #require(emit.instructions.last)
                        guard case let .binary(comparison, lhs, zero, returned) = last else {
                            Issue.record("Expected a relational comparison against zero")
                            continue
                        }
                        #expect(comparison == kirOp)
                        #expect(lhs == compared)
                        #expect(returned == result)
                        #expect(fixture.kirArena.expr(zero) == .intLiteral(0))
                        #expect(emit.instructions.dropLast().last == .constValue(result: zero, value: .intLiteral(0)))
                    }
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func legacyStringCallUsesLoweredOperandsAndKeepsThrowPolicy(throwsOnConversion: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let text = fixture.types.stringType
        let receiver = appendTypedExpr(.stringLiteral(interner.intern("4.5"), range), type: text, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: text)
        let operandLiteral = interner.intern("rhs")
        let operand = appendTypedExpr(.stringLiteral(operandLiteral, range), type: text, fixture: fixture)
        let args = throwsOnConversion ? [] : [CallArgument(expr: operand)]
        let callee = interner.intern(throwsOnConversion ? "toDouble" : "compareTo")
        let returnType = throwsOnConversion ? fixture.types.doubleType : fixture.types.intType
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: callee, typeArgs: [], args: args, range: range),
            type: returnType,
            fixture: fixture
        )

        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: callee, args: args, ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        let last = try #require(instructions.last)
        guard case let .call(symbol, _, operands, returned, canThrow, thrownResult, _, _) = last else {
            Issue.record("Expected one direct runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(returned == result)
        #expect(canThrow == throwsOnConversion)
        #expect(thrownResult == nil)
        if throwsOnConversion {
            #expect(instructions.count == 1)
            #expect(operands == [loweredReceiver])
        } else {
            try #require(instructions.count == 2)
            guard case let .constValue(loweredOperand, .stringLiteral(literal)) = instructions[0] else {
                Issue.record("Expected the original operand to be lowered once")
                return
            }
            #expect(literal == operandLiteral)
            #expect(operands == [loweredReceiver, loweredOperand])
        }
    }
}

#if canImport(Testing)
extension StringRuntimeCallShapeTests {
    @Test(arguments: [false, true])
    func selectedNominalAndFlatStringRelationsCompareReturnedValueAgainstZero(selected: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let types = fixture.types, arena = fixture.kirArena
        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Order"])
        let nominal = types.make(.classType(ClassType(classSymbol: owner)))
        let compare = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Order", "compareTo"])
        fixture.symbols.setParentSymbol(owner, for: compare)
        fixture.symbols.setFunctionSignature(FunctionSignature(receiverType: nominal, parameterTypes: [nominal],
            returnType: types.intType), for: compare)
        let operandType = selected ? nominal : types.stringType
        let range = makeRange()
        func operand(_ name: String) -> (ExprID, KIRExprID) {
            let symbol = defineSemanticSymbol(in: fixture, kind: .local, fqName: [name])
            let value = arena.appendTemporary(type: operandType)
            fixture.driver.ctx.setLocalValue(value, for: symbol)
            let expr = appendTypedExpr(.nameRef(fixture.interner.intern(name), range), type: operandType, fixture: fixture)
            fixture.bindings.bindIdentifier(expr, symbol: symbol)
            return (expr, value)
        }
        let (lhs, left) = operand("left"), (rhs, right) = operand("right")
        let cases: [(BinaryOp, KIRBinaryOp)] = [
            (.lessThan, .lessThan), (.lessOrEqual, .lessOrEqual),
            (.greaterThan, .greaterThan), (.greaterOrEqual, .greaterOrEqual),
        ]
        for (op, expected) in cases {
            let expr = appendTypedExpr(.binary(op: op, lhs: lhs, rhs: rhs, range: range), type: types.booleanType, fixture: fixture)
            if selected {
                fixture.bindings.bindCall(expr, binding: CallBinding(chosenCallee: compare, substitutedTypeArguments: [], parameterMapping: [0: 0]))
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerBinaryExpr(expr, op: op, lhs: lhs, rhs: rhs,
                ast: fixture.ast, sema: fixture.sema, arena: arena, interner: fixture.interner,
                propertyConstantInitializers: [:], instructions: &instructions)
            let calls = kirCalls(in: instructions)
            try #require(calls.count == 1)
            let call = calls[0]
            #expect(call.symbol == (selected ? compare : nil))
            #expect(call.arguments == [left, right])
            #expect(!call.canThrow)
            let compared = try #require(call.result)
            #expect(arena.exprType(compared) == types.intType)
            guard case let .binary(binary, lhs, zero, output)? = instructions.last else {
                Issue.record("Missing relational comparison"); continue
            }
            #expect(binary == expected && lhs == compared && output == result)
            #expect(arena.exprType(zero) == types.intType && arena.expr(zero) == .intLiteral(0))
            #expect(instructions.dropLast().last == .constValue(result: zero, value: .intLiteral(0)))
        }
    }
}
#endif
