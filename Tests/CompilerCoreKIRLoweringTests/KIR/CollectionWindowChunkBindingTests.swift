import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct LegacyTransformSourceArityTests {
    @Test(arguments: ["chunked", "zip"])
    func sourceArityRemainsSeparateFromExpandedCallbackSlots(member: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let list = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "List"])
        let listType = fixture.types.make(.classType(ClassType(
            classSymbol: list, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiver = appendTypedExpr(.nameRef(fixture.interner.intern("receiver"), range),
            type: listType, fixture: fixture)
        let firstType = member == "chunked" ? fixture.types.intType : listType
        let first = appendTypedExpr(.nameRef(fixture.interner.intern("first"), range),
            type: firstType, fixture: fixture)
        let callback = appendTypedExpr(
            .callableRef(receiver: nil, member: fixture.interner.intern("callback"), range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        let arena = fixture.kirArena
        let loweredReceiver = arena.appendTemporary(type: listType)
        let loweredFirst = arena.appendTemporary(type: firstType)
        let loweredCallback = arena.appendTemporary(type: fixture.types.anyType)
        let environment = arena.appendTemporary(type: fixture.types.intType)
        let callbackSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["test", "callback"])
        fixture.driver.ctx.registerCallableValue(loweredCallback, symbol: callbackSymbol,
            callee: fixture.interner.intern("callback"), captureArguments: [environment], hasClosureParam: true)
        fixture.bindings.markCollectionHOFLambdaExpr(callback)

        let lowerer = fixture.driver.callLowerer
        var normalizationInstructions: [KIRInstruction] = []
        let expanded = lowerer.addCollectionHOFClosureArguments(
            loweredArgIDs: [loweredCallback], argExprIDs: [callback], sema: fixture.sema,
            arena: arena, interner: fixture.interner, instructions: &normalizationInstructions
        )
        try #require(expanded.count == 2)
        #expect(arena.expr(expanded[0]) == .symbolRef(callbackSymbol))
        #expect(expanded[1] == environment)
        #expect(!normalizationInstructions.isEmpty)

        let result = arena.appendTemporary(type: listType)
        func lower(_ source: [CallArgument], normalized: [KIRExprID], into body: inout [KIRInstruction]) -> KIRExprID? {
            lowerer.lowerLegacyListWindowChunkCall(
                receiverExpr: receiver, calleeNameStr: member, args: source,
                ast: fixture.ast, sema: fixture.sema, arena: arena, interner: fixture.interner,
                chosenCallee: nil, loweredReceiverID: loweredReceiver, normalizedArgIDs: normalized,
                parameterMapping: [:], result: result, instructions: &body
            )
        }
        let sourceCallback = CallArgument(expr: callback)
        let sourceFirst = CallArgument(expr: first)
        let physical = [loweredFirst, loweredCallback]
        var body: [KIRInstruction] = []
        let expressionCount = arena.expressions.count
        #expect(lower([sourceCallback], normalized: expanded, into: &body) == nil)
        #expect(lower([sourceFirst, sourceFirst, sourceCallback], normalized: physical, into: &body) == nil)
        #expect(body.isEmpty && arena.expressions.count == expressionCount)

        #expect(lower([sourceFirst, sourceCallback], normalized: physical, into: &body) == result)
        let calls = kirCalls(in: body)
        try #require(calls.count == 1)
        let bridge = calls[0]
        #expect(fixture.interner.resolve(bridge.callee) == (member == "chunked"
            ? "__kk_list_chunked_transform" : "__kk_list_zip_transform"))
        try #require(bridge.arguments.count == 4)
        #expect(bridge.arguments.prefix(2).elementsEqual([loweredReceiver, loweredFirst]))
        #expect(arena.expr(bridge.arguments[2]) == .symbolRef(callbackSymbol))
        #expect(bridge.arguments[3] == environment)
        #expect(bridge.result == result && bridge.canThrow)
        let thrown = try #require(bridge.thrownResult)
        #expect(arena.exprType(thrown) == fixture.types.nullableAnyType)
    }
}

@Suite
struct CollectionChunkedBindingTests {
    @Test(arguments: [false, true])
    func selectedSourceChunkedCallbackSkipsRawHOFAdaptation(recovered: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "Box"])
        let receiverType = fixture.types.make(.classType(ClassType(classSymbol: owner)))
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let callbackType = fixture.types.make(.functionType(FunctionType(
            params: [fixture.types.intType], returnType: fixture.types.intType
        )))
        let callbackLocal = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["pkg", "callback"])
        let callbackFunction = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "callbackBody"])
        let callable = fixture.kirArena.appendExpr(.symbolRef(callbackFunction), type: callbackType)
        let capture = fixture.kirArena.appendExpr(.intLiteral(7), type: fixture.types.intType)
        fixture.driver.ctx.registerCallableValue(
            callable, symbol: callbackFunction, callee: interner.intern("callbackBody"),
            captureArguments: [capture], hasClosureParam: true
        )
        fixture.driver.ctx.setLocalValue(callable, for: callbackLocal)
        let callback = appendTypedExpr(.nameRef(interner.intern("callback"), range), type: callbackType, fixture: fixture)
        fixture.bindings.bindIdentifier(callback, symbol: callbackLocal)
        fixture.bindings.markCollectionHOFLambdaExpr(callback)

        let calleeName = interner.intern("chunked")
        let selected = fixture.symbols.define(
            kind: .function, name: calleeName, fqName: [interner.intern("pkg"), calleeName],
            declSite: range, visibility: .public, flags: .inlineFunction
        )
        fixture.symbols.setFunctionSignature(FunctionSignature(
            receiverType: receiverType, parameterTypes: [callbackType], returnType: fixture.types.intType,
            valueParameterAllowsNonLocalReturn: [true]
        ), for: selected)
        let args = [CallArgument(expr: callback)]
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
            type: fixture.types.intType, fixture: fixture
        )
        #expect(fixture.driver.callLowerer.recoverSelectedMemberCallBinding(
            exprID: call, argumentCount: args.count, sema: fixture.sema
        ) == nil)
        if recovered {
            fixture.bindings.bindCallableTarget(call, target: .symbol(selected))
        } else {
            fixture.bindings.bindCall(
                call, binding: CallBinding(chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: [0: 0])
            )
        }

        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: calleeName, args: args, ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        let selectedCalls = instructions.filter {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == selected
        }
        try #require(selectedCalls.count == 1)
        let selectedCall = try #require(selectedCalls.first)
        guard case let .call(_, _, arguments, returned, _, _, _, _) = selectedCall else { return }
        #expect(arguments == [loweredReceiver, callable])
        #expect(returned == result)
        #expect(fixture.driver.ctx.callableValueInfo(for: callable)?.captureArguments == [capture])
    }

    @Test(arguments: [false, true])
    func recoveredBindingKeepsExistingMappingAndSelectedDeclarationMetadata(callableTarget: Bool) throws {
        let f = makeKIRDirectLoweringFixture()
        let owner = defineSemanticSymbol(in: f, kind: .class, fqName: ["pkg", "Box"])
        let type = f.types.make(.classType(ClassType(classSymbol: owner)))
        let member = defineSemanticSymbol(in: f, kind: .function, fqName: ["pkg", "Box", "probe"])
        f.symbols.setParentSymbol(owner, for: member)
        f.symbols.setFunctionSignature(FunctionSignature(receiverType: type,
            parameterTypes: [f.types.intType, f.types.intType], returnType: f.types.intType), for: member)
        let range = makeRange()
        let receiver = appendTypedExpr(.intLiteral(0, range), type: type, fixture: f)
        let arguments = [1, 2].map { appendTypedExpr(.intLiteral(Int64($0), range), type: f.types.intType, fixture: f) }
        let callee = f.interner.intern("probe")
        let mappings: [[Int: Int]?] = [nil, [:], [0: 1, 1: 0], [-1: 9]]
        for mapping in mappings {
            let call = appendTypedExpr(.memberCall(receiver: receiver, callee: callee, typeArgs: [],
                args: arguments.map { CallArgument(expr: $0) }, range: range), type: f.types.intType, fixture: f)
            if let mapping {
                f.bindings.bindCall(call, binding: CallBinding(chosenCallee: .invalid,
                    substitutedTypeArguments: [type], parameterMapping: mapping, defaultArgumentOwner: owner))
            }
            if callableTarget { f.bindings.bindCallableTarget(call, target: .symbol(member)) }
            let lowerer = f.driver.callLowerer
            let selectedRoute = lowerer.recoverSelectedMemberCallBinding(exprID: call, argumentCount: arguments.count, sema: f.sema)
            #expect(selectedRoute?.chosenCallee == (callableTarget ? member : nil))
            let recovered = try #require(lowerer.recoverMemberCallBinding(exprID: call, receiverExpr: receiver,
                calleeName: callee, argumentExprs: arguments, sema: f.sema, interner: f.interner))
            #expect(recovered.chosenCallee == member)
            let expectedMapping = mapping.flatMap { $0.isEmpty ? nil : $0 } ?? [0: 0, 1: 1]
            #expect(recovered.parameterMapping == expectedMapping)
            #expect(recovered.substitutedTypeArguments.isEmpty)
            #expect(recovered.defaultArgumentOwner == nil)
            let selected = CallBinding(chosenCallee: member, substitutedTypeArguments: [type],
                parameterMapping: [:], defaultArgumentOwner: owner, dispatchReceiverSymbol: owner)
            f.bindings.bindCall(call, binding: selected)
            let existing = try #require(lowerer.recoverMemberCallBinding(exprID: call, receiverExpr: receiver,
                calleeName: callee, argumentExprs: arguments, sema: f.sema, interner: f.interner))
            #expect(existing.chosenCallee == member && existing.parameterMapping.isEmpty)
            #expect(existing.substitutedTypeArguments == [type] && existing.defaultArgumentOwner == owner)
            #expect(existing.dispatchReceiverSymbol == owner)
        }
    }

    @Test
    func selectedChunkedTransformUsesTheKotlinDeclaration() throws {
        let ctx = try kirContext(
            from: """
            package kotlin.collections
            fun Iterable<Int>.chunked(size: Int, transform: (List<Int>) -> Char): List<Char>? = null
            fun chunkedTransform(values: List<Int>, fallback: Char): List<Char>? =
                values.chunked(2) { fallback }
            fun namedChunkedTransform(values: List<Int>, fallback: Char): List<Char>? =
                values.chunked(size = 2) { fallback }
            """,
            includeStdlib: false
        )
        let kir = try #require(ctx.kir)
        let symbols = try #require(ctx.sema).symbols
        let expectedFQName = ["kotlin", "collections", "chunked"].map(ctx.interner.intern)
        for name in ["chunkedTransform", "namedChunkedTransform"] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
                return symbols.symbol(symbol)?.fqName == expectedFQName
            })
        }
    }

    @Test
    func unboundChunkedTransformRetainsItsThrowingBridge() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let listSymbol = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "List"])
        let listType = fixture.types.make(
            .classType(ClassType(classSymbol: listSymbol, args: [.invariant(fixture.types.intType)], nullability: .nonNull))
        )
        let receiver = appendTypedExpr(.intLiteral(0, range), type: listType, fixture: fixture)
        let size = appendTypedExpr(.intLiteral(2, range), type: fixture.types.intType, fixture: fixture)
        let transform = appendTypedExpr(
            .callableRef(receiver: nil, member: fixture.interner.intern("transform"), range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        let loweredReceiver = fixture.kirArena.appendTemporary(type: listType)
        let loweredSize = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let loweredTransform = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let result = fixture.kirArena.appendTemporary(type: listType)
        var instructions: [KIRInstruction] = []
        let lowered = fixture.driver.callLowerer.lowerLegacyListWindowChunkCall(
            receiverExpr: receiver, calleeNameStr: "chunked", args: [CallArgument(expr: size), CallArgument(expr: transform)],
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            chosenCallee: nil, loweredReceiverID: loweredReceiver, normalizedArgIDs: [loweredSize, loweredTransform],
            parameterMapping: [:], result: result, instructions: &instructions
        )
        #expect(lowered == result)
        #expect(instructions.contains { instruction in
            guard case let .call(nil, callee, args, returned, true, thrown?, _, _) = instruction else { return false }
            return fixture.interner.resolve(callee) == "__kk_list_chunked_transform"
                && args.count == 4 && args.prefix(2).elementsEqual([loweredReceiver, loweredSize])
                && returned == result && fixture.kirArena.exprType(thrown) == fixture.types.nullableAnyType
        })
    }
}

@Suite
struct CollectionWindowedBindingTests {
    @Test(arguments: [false, true])
    func selectedWindowedKeepsTheKotlinCalleeAndCallback(typedCallback: Bool) throws {
        let call = typedCallback
            ? "values.windowed(2, 1, false, transform = transform)"
            : "values.windowed(2, 1, false) { 'a' }"
        let ctx = try kirContext(from: """
        package kotlin.collections

        fun Iterable<Int>.windowed(
            size: Int, step: Int, partialWindows: Boolean, transform: (List<Int>) -> Char
        ): List<Char>? = null

        fun check(values: Iterable<Int>, transform: (List<Int>) -> Char): List<Char>? = \(call)
        """, includeStdlib: false)
        let body = try findKIRFunctionBody(named: "check", in: try #require(ctx.kir), interner: ctx.interner)
        let symbols = try #require(ctx.sema).symbols
        let fqn = ["kotlin", "collections", "windowed"].map(ctx.interner.intern)
        #expect(body.contains { instruction in
            guard case let .call(symbol?, _, arguments, _, _, _, _, _) = instruction else { return false }
            return symbols.symbol(symbol)?.fqName == fqn && arguments.count == 5
        })
    }

    @Test(arguments: ["unbound", "source", "artifact"])
    func onlyUnboundWindowedTransformUsesItsThrowingBridge(origin: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let list = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "List"])
        let type = fixture.types.make(.classType(ClassType(classSymbol: list, args: [.invariant(fixture.types.intType)])))
        let receiver = appendTypedExpr(.intLiteral(0, range), type: type, fixture: fixture)
        let size = appendTypedExpr(.intLiteral(2, range), type: fixture.types.intType, fixture: fixture)
        let transform = appendTypedExpr(
            .callableRef(receiver: nil, member: fixture.interner.intern("transform"), range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        let loweredReceiver = fixture.kirArena.appendTemporary(type: type)
        let loweredSize = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let loweredTransform = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let result = fixture.kirArena.appendTemporary(type: type)
        let chosen: SymbolID?
        if origin == "unbound" {
            chosen = nil
        } else {
            let fqn = ["kotlin", "collections", "windowed"].map(fixture.interner.intern)
            chosen = fixture.symbols.define(
                kind: .function, name: fqn[2], fqName: fqn,
                declSite: origin == "source" ? range : nil, visibility: .public,
                flags: origin == "artifact" ? [.importedLibrary] : []
            )
        }
        var instructions: [KIRInstruction] = []
        let lowered = fixture.driver.callLowerer.lowerLegacyListWindowChunkCall(
            receiverExpr: receiver, calleeNameStr: "windowed", args: [CallArgument(expr: size), CallArgument(expr: transform)],
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            chosenCallee: chosen, loweredReceiverID: loweredReceiver, normalizedArgIDs: [loweredSize, loweredTransform],
            parameterMapping: [:], result: result, instructions: &instructions
        )
        if chosen != nil {
            #expect(lowered == nil)
            #expect(instructions.isEmpty)
            return
        }
        #expect(lowered == result)
        let bridgeIndex = try #require(instructions.firstIndex { instruction in
            guard case let .call(nil, callee, args, returned, true, thrown?, _, _) = instruction else { return false }
            return fixture.interner.resolve(callee) == "__kk_list_windowed_transform"
                && args.count == 6 && args.prefix(2).elementsEqual([loweredReceiver, loweredSize])
                && returned == result && fixture.kirArena.exprType(thrown) == fixture.types.nullableAnyType
        })
        guard case let .call(_, _, _, _, _, thrown?, _, _) = instructions[bridgeIndex] else {
            Issue.record("Expected the checked windowed bridge")
            return
        }
        let tail = Array(instructions.dropFirst(bridgeIndex + 1))
        try #require(tail.count == 5)
        guard case let .jumpIfNotNull(_, rethrowLabel) = tail[0],
              case let .jump(continueLabel) = tail[1]
        else {
            Issue.record("Expected checked windowed continuation and rethrow labels")
            return
        }
        #expect(tail == [
            .jumpIfNotNull(value: thrown, target: rethrowLabel),
            .jump(continueLabel), .label(rethrowLabel),
            .rethrow(value: thrown), .label(continueLabel),
        ])
        #expect(rethrowLabel == continueLabel + 1)
    }
}

@Suite
struct ChunkedSizeCompatibilityTests {
    @Test(arguments: ["List", "Set", "Array", "Iterable", "Collection"])
    func unboundChunkedSizePreservesReceiverAndThrownChannel(family: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let nominalReceiver = defineSemanticSymbol(
            in: fixture, kind: .interface,
            fqName: family == "Array" ? ["kotlin", family] : ["kotlin", "collections", family]
        )
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: nominalReceiver, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let size = appendTypedExpr(.intLiteral(2, range), type: fixture.types.intType, fixture: fixture)
        let member = interner.intern("chunked")
        let arguments = [CallArgument(expr: size)]
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: member, typeArgs: [], args: arguments, range: range),
            type: receiverType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            call, receiverExpr: receiver, calleeName: member, args: arguments, ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        let bridgeIndex = try #require(instructions.firstIndex { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(name) == "__kk_list_chunked"
        })
        guard case let .call(symbol, _, operands, returned, canThrow, thrownOpt, _, _) = instructions[bridgeIndex] else {
            Issue.record("Expected the receiver-plus-size bridge")
            return
        }
        #expect(symbol == nil)
        try #require(operands.count == 2)
        #expect(operands[0] == loweredReceiver)
        guard case .intLiteral(2) = fixture.kirArena.expr(operands[1]) else {
            Issue.record("Chunk size must be the second operand")
            return
        }
        #expect(returned == result)
        #expect(canThrow)
        let thrown = try #require(thrownOpt)
        #expect(fixture.kirArena.exprType(thrown) == fixture.types.nullableAnyType)
        let tail = Array(instructions.dropFirst(bridgeIndex + 1))
        try #require(tail.count >= 5)
        guard case let .jumpIfNotNull(_, rethrowLabel) = tail[0],
              case let .jump(continueLabel) = tail[1]
        else {
            Issue.record("The bridge must check the thrown slot immediately")
            return
        }
        #expect(Array(tail.prefix(5)) == [
            .jumpIfNotNull(value: thrown, target: rethrowLabel),
            .jump(continueLabel), .label(rethrowLabel),
            .rethrow(value: thrown), .label(continueLabel),
        ])
        #expect(rethrowLabel == continueLabel + 1)
    }
}


@Suite
struct BootstrapListWindowedCallbackABITests {
    @Test
    func safeWindowedEvaluatesMappedCallbacksOnlyInsideNonNullArm() throws {
        let ctx = try kirContext(from: """
        var calls = 0
        fun factory(): (List<Int>)->String { calls++; return { "v" } }
        fun size(): Int = 2
        fun safe(xs: List<Int>?): List<String>? = xs?.windowed(transform=factory(), size=size())
        fun scalar(xs: List<Int>?): List<List<Int>>? = xs?.windowed(step=2, size=3)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "safe", in: module, interner: ctx.interner)
        let calls = kirCalls(in: body)
        let bridge = try #require(calls.first {
            ctx.interner.resolve($0.callee) == "__kk_list_windowed_transform"
        })
        let check = try #require(body.firstIndex {
            if case .jumpIfNotNull = $0 { return true }
            return false
        })
        let factories = calls.filter { ctx.interner.resolve($0.callee) == "factory" }
        let sizes = calls.filter { ctx.interner.resolve($0.callee) == "size" }
        try #require(factories.count == 1 && sizes.count == 1)
        #expect(check < factories[0].index && factories[0].index < sizes[0].index && sizes[0].index < bridge.index)
        try #require(bridge.arguments.count == 6)
        #expect(bridge.arguments[1] == sizes[0].result)
        let pointer = try #require(calls.first {
            ctx.interner.resolve($0.callee) == "kk_function_value_fn_ptr"
        }?.result)
        let environment = try #require(calls.first {
            ctx.interner.resolve($0.callee) == "kk_function_value_closure_raw"
        }?.result)
        #expect(bridge.arguments[4] == pointer && bridge.arguments[5] == environment)
        let scalar = try findKIRFunctionBody(named: "scalar", in: module, interner: ctx.interner)
        #expect(kirCalls(in: scalar).contains {
            ctx.interner.resolve($0.callee) == "__kk_list_windowed" && $0.arguments.count == 4
        })
    }

    @Test
    func typedCallbackUsesMappedRuntimeSlotsAndOpaqueExtraction() throws {
        let ctx = try kirContext(from: """
        var calls = 0
        fun factory(): (List<Int>)->String { calls++; return { "v" } }
        fun size(): Int = 2
        fun reordered(xs: List<Int>): List<String> = xs.windowed(transform=factory(), size=size())
        fun full(xs: List<Int>, transform:(List<Int>)->String):List<String> =
            xs.windowed(2,1,false,transform)
        fun scalar(xs: List<Int>):List<List<Int>> = xs.windowed(step=2, size=3)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for name in ["reordered", "full"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body)
            let bridge = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "__kk_list_windowed_transform"
            })
            try #require(bridge.arguments.count == 6)
            let pointer = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "kk_function_value_fn_ptr"
            }?.result)
            let environment = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "kk_function_value_closure_raw"
            }?.result)
            #expect(bridge.arguments[4] == pointer)
            #expect(bridge.arguments[5] == environment)
            #expect(bridge.canThrow)
            if name == "reordered" {
                let factory = calls.filter { ctx.interner.resolve($0.callee) == "factory" }
                let size = calls.filter { ctx.interner.resolve($0.callee) == "size" }
                try #require(factory.count == 1 && size.count == 1)
                #expect(factory[0].index < size[0].index && size[0].index < bridge.index)
                #expect(bridge.arguments[1] == size[0].result)
            }
        }
        let scalar = try findKIRFunctionBody(named: "scalar", in: module, interner: ctx.interner)
        let bridge = try #require(kirCalls(in: scalar).first {
            ctx.interner.resolve($0.callee) == "__kk_list_windowed"
        })
        #expect(bridge.arguments.count == 4)
        #expect(!kirCalls(in: scalar).contains {
            ctx.interner.resolve($0.callee) == "__kk_list_windowed_transform"
        })
    }
}

@Suite
struct BootstrapListChunkedCallbackABITests {
    @Test
    func mappedChunkedPreservesOpaqueCarrierAndConditionalEvaluation() throws {
        let ctx = try kirContext(from: """
        var calls = 0
        fun factory(): (List<Int>)->String { calls++; return { "v" } }
        fun size(): Int = 2
        fun direct(xs: List<Int>): List<String> = xs.chunked(transform=factory(), size=size())
        fun safe(xs: List<Int>?): List<String>? = xs?.chunked(transform=factory(), size=size())
        fun typed(xs: List<Int>, op:(List<Int>)->String): List<String> = xs.chunked(2,op)
        fun scalar(xs: List<Int>?): List<List<Int>>? = xs?.chunked(size=2)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for name in ["direct", "safe", "typed"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body)
            let bridge = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "__kk_list_chunked_transform"
            })
            try #require(bridge.arguments.count == 4)
            let pointer = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "kk_function_value_fn_ptr"
            }?.result)
            let environment = try #require(calls.first {
                ctx.interner.resolve($0.callee) == "kk_function_value_closure_raw"
            }?.result)
            #expect(bridge.arguments[2] == pointer && bridge.arguments[3] == environment)
            #expect(bridge.canThrow)
            if name != "typed" {
                let factoryCalls = calls.filter { ctx.interner.resolve($0.callee) == "factory" }
                let sizeCalls = calls.filter { ctx.interner.resolve($0.callee) == "size" }
                try #require(factoryCalls.count == 1 && sizeCalls.count == 1)
                #expect(factoryCalls[0].index < sizeCalls[0].index && sizeCalls[0].index < bridge.index)
                #expect(bridge.arguments[1] == sizeCalls[0].result)
                if name == "safe" {
                    let check = try #require(body.firstIndex {
                        if case .jumpIfNotNull = $0 { return true }
                        return false
                    })
                    #expect(check < factoryCalls[0].index)
                }
            }
        }
        let scalar = try findKIRFunctionBody(named: "scalar", in: module, interner: ctx.interner)
        #expect(kirCalls(in: scalar).contains {
            ctx.interner.resolve($0.callee) == "__kk_list_chunked" && $0.arguments.count == 2
        })
    }
}
