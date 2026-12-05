#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineNestedCaptureTests {
    @Test(arguments: [1, 2], [false, true])
    func capturesRespectTheCallbackParameterABI(captureCount: Int, hasClosureParam: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(moduleName: "CaptureABI", interner: interner, sema: sema, diagnostics: diagnostics)
        let symbol = SymbolID(rawValue: 1)
        let callable = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let allCaptures = [arena.appendTemporary(type: types.intType), arena.appendTemporary(type: types.stringType)]
        let allValues = [arena.appendExpr(.intLiteral(7), type: types.intType), arena.appendExpr(.stringLiteral(interner.intern("message")), type: types.stringType)]
        let captures = Array(allCaptures.suffix(captureCount))
        let values = Array(allValues.suffix(captureCount))
        arena.registerLambdaCaptureArgs(symbol, captureArgs: captures)
        arena.callableValueInfoByExprID[callable] = KIRCallableValueInfo(
            symbol: symbol, callee: interner.intern("callback"), captureArguments: captures,
            hasClosureParam: hasClosureParam
        )
        var emitted = KIRLoweringEmitContext()
        let arguments = InlineLoweringPass().lambdaCaptureArguments(
            for: callable, symbol: symbol, aliases: Dictionary(uniqueKeysWithValues: zip(captures, values)),
            arena: arena, ctx: ctx, into: &emitted
        )
        let shouldPack = captureCount >= 2 && hasClosureParam
        if shouldPack {
            #expect(arguments.count == 1)
            let storedValues = emitted.instructions.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_array_set" else { return nil }
                return arguments.last
            }
            #expect(storedValues == values)
            let allocatedSlots = emitted.instructions.compactMap { instruction -> Int64? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_object_new",
                      let first = arguments.first,
                      case let .intLiteral(value)? = arena.expr(first) else { return nil }
                return value
            }
            let fieldOffsets = emitted.instructions.compactMap { instruction -> Int64? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_array_set",
                      arguments.count > 1,
                      case let .intLiteral(value)? = arena.expr(arguments[1]) else { return nil }
                return value
            }
            let expectedLayout = LeanClosureCapturePlanner.authoritativeDecision(
                captureCount: captureCount,
                captureIndex: 0
            )
            #expect(allocatedSlots == [expectedLayout.slotCount])
            #expect(fieldOffsets == (0 ..< captureCount).map {
                LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: $0
                ).fieldOffset
            })
        } else {
            #expect(arguments == values)
            #expect(emitted.instructions.isEmpty)
        }
        #expect(arena.lambdaCaptureArgsBySymbol[symbol] == captures)
    }

    @Test
    func expressionCaptureMapWinsForArgumentsAndClonedCaptures() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        let callable = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let cloned = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let expressionCapture = arena.appendTemporary(type: types.stringType)
        let symbolCapture = arena.appendTemporary(type: types.stringType)
        let expressionValue = arena.appendExpr(.stringLiteral(interner.intern("expression")), type: types.stringType)
        let symbolValue = arena.appendExpr(.stringLiteral(interner.intern("symbol")), type: types.stringType)
        arena.registerLambdaCaptureArgs(symbol, captureArgs: [symbolCapture])
        let pass = InlineLoweringPass()
        pass.lambdaCaptureArgsByExpr[callable] = [expressionCapture]
        arena.callableValueInfoByExprID[callable] = KIRCallableValueInfo(
            symbol: symbol, callee: interner.intern("callback"), captureArguments: [expressionCapture],
            hasClosureParam: false
        )
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(moduleName: "CapturePriority", interner: interner, sema: sema, diagnostics: diagnostics)
        var emitted = KIRLoweringEmitContext()
        let arguments = pass.lambdaCaptureArguments(
            for: callable, symbol: symbol, aliases: [expressionCapture: expressionValue, symbolCapture: symbolValue],
            arena: arena, ctx: ctx, into: &emitted
        )
        #expect(arguments == [expressionValue])
        #expect(emitted.instructions.isEmpty)

        pass.recordClonedLambdaCaptures(
            source: callable, cloned: cloned, value: .symbolRef(symbol),
            aliases: [expressionCapture: expressionValue, symbolCapture: symbolValue], arena: arena
        )
        #expect(pass.lambdaCaptureArgsByExpr[cloned] == [expressionValue])
        let clonedInfo = try #require(arena.callableValueInfo(for: cloned))
        #expect(clonedInfo.captureArguments == [expressionValue])
        #expect(arena.lambdaCaptureArgsBySymbol[symbol] == [symbolCapture])
    }

    @Test(arguments: [false, true])
    func clonedCapturesRemainAvailableToCoroutineLowering(hasCallableInfo: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        let name = interner.intern("capturedBlock")
        let source = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let capture = arena.appendTemporary(type: types.intType)
        let first = arena.appendExpr(.intLiteral(7), type: types.intType)
        let second = arena.appendExpr(.intLiteral(11), type: types.intType)
        let firstClone = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let secondClone = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        arena.registerLambdaCaptureArgs(symbol, captureArgs: [capture])
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: name, params: [], returnType: types.unitType,
            body: [.returnUnit], isSuspend: true, isInline: false
        )))
        if hasCallableInfo {
            arena.callableValueInfoByExprID[source] = KIRCallableValueInfo(
                symbol: symbol, callee: name, captureArguments: [capture], hasClosureParam: true
            )
        }
        let pass = InlineLoweringPass()
        pass.recordClonedLambdaCaptures(
            source: source, cloned: firstClone, value: .symbolRef(symbol),
            aliases: [capture: first], arena: arena
        )
        pass.recordClonedLambdaCaptures(
            source: source, cloned: secondClone, value: .symbolRef(symbol),
            aliases: [capture: second], arena: arena
        )
        let firstInfo = try #require(arena.callableValueInfo(for: firstClone))
        let secondInfo = try #require(arena.callableValueInfo(for: secondClone))
        #expect(firstInfo.captureArguments == [first])
        #expect(secondInfo.captureArguments == [second])
        #expect(firstInfo.hasClosureParam == hasCallableInfo)
        #expect(secondInfo.hasClosureParam == hasCallableInfo)
        #expect(arena.lambdaCaptureArgsBySymbol[symbol] == [capture])
    }

    @Test(arguments: [false, true], [false, true])
    func lambdaReturnsCallerArgument(captured: Bool, bodylessSnapshot: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let lambdaSymbol = SymbolID(rawValue: 1)
        let visitSymbol = SymbolID(rawValue: 2)
        let captureParam = SymbolID(rawValue: 11)
        let lambdaParam = SymbolID(rawValue: 12)
        let valueParam = SymbolID(rawValue: 13)
        let actionParam = SymbolID(rawValue: 14)
        func ref(_ symbol: SymbolID) -> KIRExprID {
            arena.appendExpr(.symbolRef(symbol), type: types.intType)
        }
        func function(
            _ symbol: SymbolID, _ name: String, _ params: [SymbolID],
            _ body: [KIRInstruction], inline: Bool = false, bodyless: Bool = false
        ) -> KIRFunction {
            KIRFunction(
                symbol: symbol, name: interner.intern(name),
                params: params.map { KIRParameter(symbol: $0, type: types.intType) },
                returnType: types.intType, body: body, isSuspend: false,
                isInline: inline, isInlineOnly: bodyless
            )
        }
        let returnedParam = captured ? captureParam : lambdaParam
        let returnedValue = ref(returnedParam)
        let lambda = function(lambdaSymbol, "lambda", captured ? [captureParam, lambdaParam] : [lambdaParam], [
            .constValue(result: returnedValue, value: .symbolRef(returnedParam)),
            .returnValue(returnedValue),
        ])
        let value = ref(valueParam)
        let action = ref(actionParam)
        let visitResult = arena.appendTemporary(type: types.intType)
        let visit = function(visitSymbol, "visit", [valueParam, actionParam], [
            .constValue(result: value, value: .symbolRef(valueParam)),
            .constValue(result: action, value: .symbolRef(actionParam)),
            .call(callee: LoweringTestRuntime.callee("function_invoke", interner: interner),
                  arguments: [action, value], result: visitResult, canThrow: false),
            .returnValue(visitResult),
        ], inline: true, bodyless: bodylessSnapshot)
        let seven = arena.appendExpr(.intLiteral(7), type: types.intType)
        let eleven = arena.appendExpr(.intLiteral(11), type: types.intType)
        if captured { arena.registerLambdaCaptureArgs(lambdaSymbol, captureArgs: [seven]) }
        let lambdaRef = ref(lambdaSymbol)
        let result = arena.appendTemporary(type: types.intType)
        let caller = function(SymbolID(rawValue: 3), "caller", [], [
            .constValue(result: seven, value: .intLiteral(7)),
            .constValue(result: eleven, value: .intLiteral(11)),
            .constValue(result: lambdaRef, value: .symbolRef(lambdaSymbol)),
            .call(symbol: visitSymbol, callee: visit.name, arguments: [eleven, lambdaRef],
                  result: result, canThrow: false),
            .returnValue(result),
        ])
        let callerID = arena.appendDecl(.function(caller))
        for fn in [visit, lambda] { _ = arena.appendDecl(.function(fn)) }
        let module = KIRModule(files: [], arena: arena)
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        try InlineLoweringPass().run(module: module, ctx: KIRContext(
            diagnostics: context.diagnostics, options: context.options, interner: interner
        ))
        #expect(!context.diagnostics.hasError)
        let lowered = try #require(arena.decl(callerID)?.function)
        let copies = lowered.body.compactMap { instruction -> KIRExprID? in
            guard case let .copy(from, _) = instruction else { return nil }
            return from
        }
        #expect(copies.contains(captured ? seven : eleven))
        #expect(!lowered.body.contains { if case .constValue(_, .unit) = $0 { true } else { false } })
    }

    @Test(arguments: [false, true], [false, true])
    func nestedCapturesUseCallerSlots(nonLocalReturn: Bool, bodylessSnapshot: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let outerSymbol = SymbolID(rawValue: 1)
        let innerSymbol = SymbolID(rawValue: 2)
        let visitSymbol = SymbolID(rawValue: 3)
        let offsetSymbol = SymbolID(rawValue: 4)
        let outerParam = SymbolID(rawValue: 11)
        let captureParam = SymbolID(rawValue: 12)
        let offsetParam = SymbolID(rawValue: 13)
        let valueParam = SymbolID(rawValue: 14)
        let actionParam = SymbolID(rawValue: 15)
        let blockParam = SymbolID(rawValue: 16)
        func ref(_ symbol: SymbolID) -> KIRExprID {
            arena.appendExpr(.symbolRef(symbol), type: types.intType)
        }
        func invoke(_ args: [KIRExprID], result: KIRExprID) -> KIRInstruction {
            .call(callee: LoweringTestRuntime.callee("function_invoke", interner: interner),
                  arguments: args, result: result, canThrow: false)
        }
        func function(
            _ symbol: SymbolID, _ name: String, _ params: [SymbolID],
            _ body: [KIRInstruction], inline: Bool = false, bodyless: Bool = false
        ) -> KIRFunction {
            KIRFunction(
                symbol: symbol, name: interner.intern(name),
                params: params.map { KIRParameter(symbol: $0, type: types.intType) },
                returnType: types.intType, body: body, isSuspend: false,
                isInline: inline, isInlineOnly: bodyless
            )
        }

        let outerValue = ref(outerParam)
        let capture = ref(captureParam)
        let offset = ref(offsetParam)
        let sum = arena.appendTemporary(type: types.intType)
        let innerRef = ref(innerSymbol)
        arena.registerLambdaCaptureArgs(innerSymbol, captureArgs: [outerValue])
        let inner = function(innerSymbol, "inner", [captureParam, offsetParam], [
            .constValue(result: capture, value: .symbolRef(captureParam)),
            .constValue(result: offset, value: .symbolRef(offsetParam)),
            .binary(op: .add, lhs: capture, rhs: offset, result: sum),
            nonLocalReturn ? .nonLocalReturn(sum) : .returnValue(sum),
        ])

        let block = ref(blockParam)
        let three = arena.appendExpr(.intLiteral(3), type: types.intType)
        let offsetResult = arena.appendTemporary(type: types.intType)
        let withOffset = function(offsetSymbol, "withOffset", [blockParam], [
            .constValue(result: block, value: .symbolRef(blockParam)),
            .constValue(result: three, value: .intLiteral(3)),
            invoke([block, three], result: offsetResult),
            .returnValue(offsetResult),
        ], inline: true, bodyless: bodylessSnapshot)
        let outerResult = arena.appendTemporary(type: types.intType)
        let outer = function(outerSymbol, "outer", [outerParam], [
            .constValue(result: outerValue, value: .symbolRef(outerParam)),
            .constValue(result: innerRef, value: .symbolRef(innerSymbol)),
            .call(symbol: offsetSymbol, callee: withOffset.name, arguments: [innerRef],
                  result: outerResult, canThrow: false),
            .returnValue(outerResult),
        ])

        let value = ref(valueParam)
        let action = ref(actionParam)
        let visitResult = arena.appendTemporary(type: types.intType)
        let visit = function(visitSymbol, "visit", [valueParam, actionParam], [
            .constValue(result: value, value: .symbolRef(valueParam)),
            .constValue(result: action, value: .symbolRef(actionParam)),
            invoke([action, value], result: visitResult),
            .returnValue(visitResult),
        ], inline: true)

        let outerRef = ref(outerSymbol)
        let seven = arena.appendExpr(.intLiteral(7), type: types.intType)
        let eleven = arena.appendExpr(.intLiteral(11), type: types.intType)
        let firstResult = arena.appendTemporary(type: types.intType)
        let secondResult = arena.appendTemporary(type: types.intType)
        let caller = function(SymbolID(rawValue: 5), "caller", [], [
            .constValue(result: seven, value: .intLiteral(7)),
            .constValue(result: eleven, value: .intLiteral(11)),
            .constValue(result: outerRef, value: .symbolRef(outerSymbol)),
            .call(symbol: visitSymbol, callee: visit.name, arguments: [seven, outerRef],
                  result: firstResult, canThrow: false),
            .call(symbol: visitSymbol, callee: visit.name, arguments: [eleven, outerRef],
                  result: secondResult, canThrow: false),
            .returnValue(secondResult),
        ])
        let callerID = arena.appendDecl(.function(caller))
        for fn in [visit, withOffset, outer, inner] { _ = arena.appendDecl(.function(fn)) }
        let module = KIRModule(files: [], arena: arena)
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        try InlineLoweringPass().run(module: module, ctx: KIRContext(
            diagnostics: context.diagnostics, options: context.options, interner: interner
        ))
        #expect(!context.diagnostics.hasError)
        let lowered = try #require(arena.decl(callerID)?.function)
        let sums = lowered.body.compactMap { instruction -> (KIRExprID, KIRExprID)? in
            guard case let .binary(.add, lhs, rhs, _) = instruction else { return nil }
            return (lhs, rhs)
        }
        #expect(sums.map { $0.0 } == [seven, eleven])
        #expect(sums.allSatisfy { arena.expr($0.1) == .intLiteral(3) })
        #expect(arena.lambdaCaptureArgsBySymbol[innerSymbol] == [outerValue])
        #expect(!lowered.body.contains { if case .nonLocalReturn = $0 { true } else { false } })
        #expect(!lowered.body.contains { if case .call = $0 { true } else { false } })
    }
}
#endif
