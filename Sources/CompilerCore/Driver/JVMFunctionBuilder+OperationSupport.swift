import Foundation

extension JVMFunctionBuilder {
    func annotationConstruction(_ args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard let binding = program.sema.bindings.callBinding(for: id),
              program.sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor,
              let owner = program.sema.symbols.parentSymbol(for: binding.chosenCallee),
              program.sema.symbols.symbol(owner)?.kind == .annotationClass,
              let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee) else { return nil }
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let map: JVMValueType = .reference("java/util/Map", nullable: false)
        let values = try constructJDK("java/util/LinkedHashMap")
        let parameterSymbols = signature.valueParameterSymbols.map { program.sema.symbols.symbol($0) }
        let mappingPlan = requireLeanResult(LeanParser.jvmAnnotationArgumentMapping(
            parameterSymbolPresent: parameterSymbols.map { $0 != nil },
            arguments: args.enumerated().map { index, argument in
                JVMAnnotationArgumentMappingFact(
                    boundParameterIndex: binding.parameterMapping[index],
                    isSpread: argument.isSpread
                )
            }
        ))
        for (index, argument) in args.enumerated() {
            guard mappingPlan.rows.indices.contains(index),
                  case let .valid(parameter) = mappingPlan.rows[index],
                  parameterSymbols.indices.contains(parameter), let symbol = parameterSymbols[parameter] else {
                throw fail("Unsupported JVM annotation constructor argument mapping.", id)
            }
            let name = try constant(.string(context.interner.resolve(symbol.name)), .string)
            let value = try requireValue(argument.expr)
            _ = try jdkCall("java/util/Map", "put", [object, object], object,
                            receiver: values, arguments: [name, value], interface: true)
        }
        let type = try program.expressionType(id)
        let klass = try jdkCall("kotlin/jvm/internal/Reflection", "getOrCreateKotlinClass",
                                [.reference("java/lang/Class", nullable: false)], .reference("kotlin/reflect/KClass", nullable: false),
                                arguments: [javaClass(type)])!
        let constructors = try jdkCall("kotlin/reflect/KClass", "getConstructors", [], .reference("java/util/Collection", nullable: false), receiver: klass, interface: true)!
        let constructorIterator = try jdkCall("java/util/Collection", "iterator", [], .reference("java/util/Iterator", nullable: false), receiver: constructors, interface: true)!
        let constructor = try jdkCall("java/util/Iterator", "next", [], object, receiver: constructorIterator, interface: true, resolved: .reference("kotlin/reflect/KFunction", nullable: false))!
        let parameters = try jdkCall("kotlin/reflect/KCallable", "getParameters", [], .reference("java/util/List", nullable: false), receiver: constructor, interface: true)!
        let iterator = try jdkCall("java/lang/Iterable", "iterator", [], .reference("java/util/Iterator", nullable: false), receiver: parameters, interface: true)!
        let arguments = try constructJDK("java/util/LinkedHashMap")
        let loop = label(), end = label(), next = label()
        mark(loop)
        let available = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
        instructions.append(.jumpIfFalse(available, end))
        let parameter = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true, resolved: .reference("kotlin/reflect/KParameter", nullable: false))!
        let name = try jdkCall("kotlin/reflect/KParameter", "getName", [], .reference("java/lang/String", nullable: true), receiver: parameter, interface: true)!
        let hasArgument = try jdkCall("java/util/Map", "containsKey", [object], .boolean, receiver: values, arguments: [name], interface: true)!
        instructions.append(.jumpIfFalse(hasArgument, next))
        let value = try jdkCall("java/util/Map", "get", [object], object, receiver: values, arguments: [name], interface: true)!
        _ = try jdkCall("java/util/Map", "put", [object, object], object, receiver: arguments, arguments: [parameter, value], interface: true)
        mark(next); jump(loop); mark(end)
        let result = try jdkCall("kotlin/reflect/KCallable", "callBy", [map], object, receiver: constructor, arguments: [arguments], interface: true, resolved: type)
        return JVMIntrinsicResult(value: result)
    }
}

extension JVMFunctionBuilder {
    func kotlinAssertCall(_ args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard let binding = program.sema.bindings.callBinding(for: id),
              let symbol = program.sema.symbols.symbol(binding.chosenCallee),
              symbol.fqName == KnownCompilerNames(interner: context.interner).kotlinAssertFQName else { return nil }

        if context.options.assertionsMode == .alwaysDisable {
            return JVMIntrinsicResult(value: nil)
        }

        let selectedMode = context.options.runtimeFlags.reversed().first { $0.hasPrefix("assertions=") }
        if context.options.assertionsMode == .jvm, selectedMode == "assertions=jvm" {
            guard let owner = reference.owner else { throw fail("Missing JVM assertion caller class.", id) }
            let klass = try value(.reference("java/lang/Class", nullable: false))
            instructions.append(.classLiteral(owner, klass))
            guard let enabled = try jdkCall("java/lang/Class", "desiredAssertionStatus", [], .boolean, receiver: klass) else {
                throw fail("Missing JVM assertion status result.", id)
            }
            let end = label()
            instructions.append(.jumpIfFalse(enabled, end))
            guard let result = try inlineCall(args, id: id) else { throw fail("Missing JVM assert inline declaration.", id) }
            mark(end)
            return result
        }

        return try inlineCall(args, id: id)
    }
}

extension JVMFunctionBuilder {
    func stdlibBitIntrinsic(_ callee: SymbolID, args: [CallArgument]) throws -> LeanJVMBitIntrinsicPlanner.Intrinsic? {
        let symbols = program.sema.symbols
        guard let symbol = symbols.symbol(callee),
              let declaredReceiver = symbols.functionSignature(for: callee)?.receiverType
        else { return nil }

        let file = symbol.declSite?.start.file
        let origin: LeanJVMBitIntrinsicPlanner.Origin
        if let file, context.jvmImports?.declarationFiles.contains(file) == true {
            origin = .classpath
        } else {
            origin = switch file.flatMap({ context.sourceManager.origin(of: $0) }) {
            case .bundledStdlib: .bundledStdlib
            case .residualStdlib: .residualStdlib
            case .user: .user
            case nil: .synthetic
            }
        }

        let types = program.sema.types
        let receiver: LeanJVMBitIntrinsicPlanner.Receiver = switch types.kind(of: program.specialized(declaredReceiver)) {
        case .primitive(.float, .nonNull): .float
        case .primitive(.double, .nonNull): .double
        default: .other
        }

        let companion: [InternedString]
        if case let .classType(type) = types.kind(of: declaredReceiver) {
            companion = symbols.symbol(type.classSymbol)?.fqName ?? []
        } else {
            companion = []
        }
        return try LeanJVMBitIntrinsicPlanner.select(
            callee: symbol.fqName.map(context.interner.resolve), origin: origin, receiver: receiver,
            companion: companion.map(context.interner.resolve), argumentCount: args.count, spread: args.first?.isSpread ?? false
        )
    }

    func emitFromBits(_ intrinsic: LeanJVMBitIntrinsicPlanner.Intrinsic, argument: ExprID, receiver: ExprID?, id: ExprID) throws -> JVMValue? {
        if let receiver { _ = try expression(receiver, discarded: true) }
        return try emitBitIntrinsic(intrinsic, operand: requireValue(argument), id: id)
    }

    func emitBitIntrinsic(_ intrinsic: LeanJVMBitIntrinsicPlanner.Intrinsic, operand: JVMValue, id: ExprID) throws -> JVMValue? {
        let method = intrinsic.method
        return try jdkCall(
            method.owner, method.name, [method.parameter], method.result, arguments: [operand],
            resolved: program.expressionType(id)
        )
    }
}

extension JVMFunctionBuilder {
    struct ResolvedCompoundResult {
        let value: JVMValue?
        let mutatesReceiver: Bool
    }

    func resolvedCompoundCall(_ op: CompoundAssignOp, receiver: JVMValue, rhs: ExprID, id: ExprID) throws -> ResolvedCompoundResult? {
        guard let binding = program.sema.bindings.callBinding(for: id),
              let symbol = program.sema.symbols.symbol(binding.chosenCallee) else { return nil }
        let names: [CompoundAssignOp: (String, String)] = [
            .plusAssign: ("plusAssign", "plus"), .minusAssign: ("minusAssign", "minus"),
            .timesAssign: ("timesAssign", "times"), .divAssign: ("divAssign", "div"),
            .modAssign: ("remAssign", "rem"),
        ]
        guard let names = names[op] else { return nil }
        let name = context.interner.resolve(symbol.name)
        guard name == names.0 || name == names.1 else { return nil }
        let mutatesReceiver = name == names.0
        let expected: JVMValueType = mutatesReceiver ? .unit : receiver.type
        let args = [CallArgument(expr: rhs)]
        guard let call = try inlineCall(args, receiverValue: receiver, id: id, expectedResult: expected)
            ?? sourceCall(args, receiverValue: receiver, id: id, expectedResult: expected)
            ?? textLibraryCall(args, receiverValue: receiver, id: id, expectedResult: expected) else { return nil }
        if !mutatesReceiver && call.value == nil && !terminated {
            throw fail("Resolved JVM compound operator requires a value.", id)
        }
        return ResolvedCompoundResult(value: call.value, mutatesReceiver: mutatesReceiver)
    }

    func resolvedIncrementDecrementValue(receiver: JVMValue, id: ExprID, expectedResult: JVMValueType) throws -> JVMValue? {
        let call = try inlineCall([], receiverValue: receiver, id: id, expectedResult: expectedResult)
            ?? sourceCall([], receiverValue: receiver, id: id, expectedResult: expectedResult)
            ?? textLibraryCall([], receiverValue: receiver, id: id, expectedResult: expectedResult)
        return call?.value
    }
}

extension JVMFunctionBuilder {
    func enumValuesCall(_ args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard args.isEmpty,
              let type = program.sema.bindings.callBinding(for: id)?.substitutedTypeArguments.first else {
            return nil
        }
        let actual = program.specialized(type)
        if case let .classType(enumType) = program.sema.types.kind(of: actual),
           enumType.nullability == .nonNull,
           program.sema.symbols.symbol(enumType.classSymbol)?.kind == .enumClass {
            let owner = try program.className(enumType.classSymbol)
            let resultType = try program.expressionType(id)
            return JVMIntrinsicResult(value: try jdkCall(owner, "values", [], resultType, resolved: resultType))
        }

        return nil
    }
}

extension JVMFunctionBuilder {
    func boundary() -> Int {
        let id = label(); instructions.append(.regionBoundary(id)); return id
    }
    func closeRegion(_ index: Int) {
        guard let start = activeRegions[index].start else { return }
        let end = boundary()
        activeRegions[index].segments.append((start, end)); activeRegions[index].start = nil
    }
    /// Inline finally on each escaping edge. Split protected ranges so an
    /// exception from this copy cannot re-enter the same finally or catches.
    func emitFinalizers(leavingLoop: Int? = nil, leavingInline: Int? = nil) throws {
        guard !finalizers.isEmpty else { return }
        let saved = finalizers
        defer { finalizers = saved }
        let indices = LeanParser.jvmExitedFinalizerIndices(
            loopDepths: saved.map { $0.loops.count }, leavingLoop: leavingLoop, leavingInline: leavingInline
        )
        for index in indices {
            let frame = finalizers.remove(at: index)
            let live = LeanParser.jvmLiveFinalizerRegions(
                regionDepth: frame.regionDepth, activeStarts: activeRegions.map { $0.start != nil }
            )
            for i in live { closeRegion(i) }
            try emitFinalizer(frame)
            for i in live { activeRegions[i].start = boundary() }
            if terminated { return }
        }
    }
    func emitFinalizer(_ frame: FinallyFrame) throws {
        let savedScopes = scopes, savedLoops = loops
        let savedThis = thisValue, savedReceiver = extensionValue, savedContexts = contextualReceivers, savedArguments = inlineArguments, savedReturns = inlineReturns, savedLambda = lambdaID
        scopes = frame.scopes; loops = frame.loops
        thisValue = frame.dispatch; extensionValue = frame.receiver; contextualReceivers = frame.contexts
        inlineArguments = frame.arguments; inlineReturns = frame.returns; lambdaID = frame.lambda
        defer {
            scopes = savedScopes; loops = savedLoops
            thisValue = savedThis; extensionValue = savedReceiver; contextualReceivers = savedContexts
            inlineArguments = savedArguments; inlineReturns = savedReturns; lambdaID = savedLambda
        }
        if declaration.isInline { instructions.append(.inlineFinallyMarker(frame.regionDepth + 1, start: true)) }
        _ = try expression(frame.body, discarded: true)
        if declaration.isInline, !terminated { instructions.append(.inlineFinallyMarker(frame.regionDepth + 1, start: false)) }
    }
    func tryExpression(_ id: ExprID, _ body: ExprID, _ catches: [CatchClause], _ finalizer: ExprID?, discarded: Bool = false) throws -> JVMValue? {
        let type = try program.expressionType(id)
        let result = discarded || type == .unit ? nil : try value(type)
        let end = label(), depth = activeRegions.count
        let frame = finalizer.map { FinallyFrame(body: $0, scopes: scopes, loops: loops, regionDepth: depth, dispatch: thisValue, receiver: extensionValue, contexts: contextualReceivers, arguments: inlineArguments, returns: inlineReturns, lambda: lambdaID) }
        let preserved = pendingAllocations + (beforeDelegation ? [thisValue].compactMap { $0 } : [])
        if let frame { finalizers.append(frame) }
        let start = boundary()
        activeRegions.append((start, []))
        var normal = false
        func finishBranch(_ source: JVMValue?, from expression: ExprID) throws {
            if terminated { return }
            if let result {
                guard let source else { throw fail("JVM try expression branch has no value.", id) }
                instructions.append(.copy(try convert(source, from: expression, to: type), result))
            }
            if let frame {
                let saved = finalizers; finalizers.removeLast()
                try emitFinalizer(frame)
                finalizers = saved
            }
            if !terminated { normal = true; jump(end) }
        }
        let source = try expression(body, discarded: discarded)
        closeRegion(depth)
        let bodyRegions = activeRegions.removeLast().segments
        try finishBranch(source, from: body)
        var catchRegions: [(Int, Int)] = []
        for clause in catches {
            guard let binding = program.sema.bindings.catchClauseBinding(for: clause.body) else { throw fail("Missing JVM catch binding.", id) }
            let type = try program.type(binding.parameterType)
            guard let name = type.referenceName else { throw fail("JVM catch must name an exception class.", id) }
            let handler = label(), exception = try value(type)
            for segment in bodyRegions { handlers.append(JVMExceptionHandler(start: segment.0, end: segment.1, handler: handler, type: name)) }
            instructions.append(.exceptionHandler(handler, exception, preserving: preserved)); terminated = false
            scopes.append([:])
            if let name = clause.paramName { scopes[scopes.count - 1][name] = Local(value: exception, mutable: false) }
            activeRegions.append((boundary(), []))
            let source = try expression(clause.body, discarded: discarded)
            closeRegion(depth); catchRegions += activeRegions.removeLast().segments
            scopes.removeLast()
            try finishBranch(source, from: clause.body)
        }
        if let frame {
            finalizers.removeLast()
            let handler = label(), exception = try value(.reference("java/lang/Throwable", nullable: false))
            for segment in bodyRegions + catchRegions { handlers.append(JVMExceptionHandler(start: segment.0, end: segment.1, handler: handler, type: nil)) }
            instructions.append(.exceptionHandler(handler, exception, preserving: preserved)); terminated = false
            try emitFinalizer(frame)
            if !terminated { instructions.append(.throwValue(exception)); terminated = true }
        }
        if normal { mark(end) } else { terminated = true }
        return result
    }
}

extension JVMFunctionBuilder {
    func nominalPropertyInvocation(_ id: ExprID, receiver: ExprID, args: [CallArgument]) throws -> JVMIntrinsicResult? {
        guard let binding = program.sema.bindings.invokeOperatorPropertyCalls[id] else { return nil }
        if case .functionType = program.sema.types.kind(of: binding.propertyType) { return nil }

        let object = try requireValue(receiver)
        let raw: JVMValue
        if let property = program.properties[binding.property] {
            raw = try readProperty(property, receiver: object, at: id, special: isSuper(receiver), superReceiver: receiver)
        } else if program.sema.symbols.externalLinkName(for: binding.property) == "kk_char_code" {
            raw = try convert(object, to: .int)
        } else if object.type.referenceName?.hasPrefix("[") == true,
                  isBuiltinArraySizeProperty(binding.property)
        {
            raw = try textLength(object)
        } else if let owner = program.sema.symbols.parentSymbol(for: binding.property),
                  let ownerKind = program.sema.symbols.symbol(owner)?.kind,
                  ownerKind == .class || ownerKind == .interface,
                  program.sema.symbols.extensionPropertyReceiverType(for: binding.property) == nil,
                  let property = resolvedPropertyBinding(for: binding.property),
                  property.field == nil, !property.getter.isStatic,
                  property.getter.parameters.isEmpty,
                  context.jvmImports?.classes[property.getter.owner]?.methods.contains(where: {
                      $0.name == property.getter.name && $0.descriptor == property.getter.descriptor && !$0.isStatic
                  }) == true {
            // Use the existing physical instance getter selected for the property;
            // receiver and getter are evaluated once before the selected invoke.
            raw = try readProperty(property, receiver: object, at: id, special: isSuper(receiver), superReceiver: receiver)
        } else {
            throw fail("Unsupported JVM callable property.", id)
        }
        let function = try convert(raw, to: program.type(binding.propertyType))
        let saved = evaluatedOperands
        evaluatedOperands[receiver] = function
        defer { evaluatedOperands = saved }
        if let result = try inlineCall(args, receiver: receiver, id: id) { return result }
        if let result = try textLibraryCall(args, receiver: receiver, id: id) { return result }
        if let result = try sourceCall(args, receiver: receiver, id: id) { return result }
        if let result = try extensionOrInvoke(receiver, name: context.interner.intern("invoke"), args: args, id: id) { return result }
        if let call = program.sema.bindings.callBinding(for: id),
           let method = program.methods[call.chosenCallee] ?? context.jvmImports?.method(for: call.chosenCallee) {
            return JVMIntrinsicResult(value: try foreign(method, receiver: method.isStatic ? nil : function, args: args, id: id))
        }
        throw fail("Missing JVM property invoke target.", id)
    }

    private func isBuiltinArraySizeProperty(_ symbol: SymbolID) -> Bool {
        let symbols = program.sema.symbols
        let names = KnownCompilerNames(interner: context.interner)
        guard let property = symbols.symbol(symbol), property.kind == .property,
              property.name == names.size,
              let parent = symbols.parentSymbol(for: symbol),
              let owner = symbols.symbol(parent)
        else { return false }
        // JVM signature stubs declare this property without a Native runtime
        // link name. The same canonical property uses the arraylength opcode.
        return owner.fqName == [names.kotlin, owner.name] && names.isArrayLikeName(owner.name)
    }

}

extension JVMFunctionBuilder {
    func implicitExtensionReceiver(_ id: ExprID) -> JVMValue? {
        let bindings = program.sema.bindings
        let memberExtension = bindings.callBinding(for: id).flatMap {
            program.sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee)
        } != nil
        return LeanParser.JVMImplicitReceiver.resolve(memberExtension: memberExtension) { source in
            switch source {
            case .contextual:
                bindings.implicitExtensionReceiver(for: id).flatMap { contextualReceivers[$0] }
            case .outer:
                bindings.implicitReceiverOuterReceiver(for: id).flatMap { contextualReceivers[$0] }
            case .extensionValue:
                extensionValue
            case .thisValue:
                thisValue
            }
        }
    }
}

extension JVMFunctionBuilder {
    func resultCompanionCall(_ symbolID: SymbolID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let symbol = program.sema.symbols.symbol(symbolID)
        let ownerName = program.sema.symbols.parentSymbol(for: symbolID).flatMap {
            try? program.className($0)
        } ?? ""
        let calleeName = symbol.map { context.interner.resolve($0.name) } ?? ""
        let isUserDeclaration = symbol?.declSite.map {
            context.sourceManager.origin(of: $0.start.file) == .user
        } ?? false
        let decision = requireLeanResult(LeanJVMResultCompanionCall.decision(
            ownerName: ownerName,
            calleeName: calleeName,
            isResolved: symbol != nil,
            isUserDeclaration: isUserDeclaration,
            argumentCount: args.count,
            stdlibOnly: context.options.stdlibOnly
        ))
        guard decision.lowering != .passThrough,
              args.count == Int(decision.argumentEvaluationCount),
              let argumentExpr = args.first?.expr
        else { return nil }

        let argument = try requireValue(argumentExpr)
        let carrier: JVMValueType = .reference("java/lang/Object", nullable: true)
        let resultType = try program.expressionType(id)
        switch decision.lowering {
        case .successCarrier:
            // The payload is a generic Object boundary, not the value
            // carrier of a nested nominal value-class argument.
            if resultType.descriptor == carrier.descriptor,
               let semantic = program.sema.bindings.exprType(for: argumentExpr),
               let box = JVMClasspathIndex.nominalBoxForErasedObject(
                   program.specialized(semantic), carrier: argument.type, sema: program.sema, ctx: context
               ) {
                let nominal = try convert(argument, to: box)
                let erased = try value(resultType)
                instructions.append(.copy(nominal, erased))
                return JVMIntrinsicResult(value: erased)
            }
            return JVMIntrinsicResult(value: try convert(argument, to: resultType))
        case .successBoxed:
            let value = try convert(argument, to: carrier)
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/Result",
                "box-impl",
                [carrier],
                resultType,
                arguments: [value]
            ))
        case .failureCarrier:
            let throwable: JVMValueType = .reference("java/lang/Throwable", nullable: false)
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/ResultKt",
                "createFailure",
                [throwable],
                carrier,
                arguments: [argument],
                resolved: resultType
            ))
        case .failureBoxed:
            let throwable: JVMValueType = .reference("java/lang/Throwable", nullable: false)
            let failure = try jdkCall(
                "kotlin/ResultKt",
                "createFailure",
                [throwable],
                carrier,
                arguments: [argument]
            )!
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/Result",
                "box-impl",
                [carrier],
                resultType,
                arguments: [failure]
            ))
        default:
            throw fail("Lean selected an invalid JVM Result companion lowering.", id)
        }
    }
}

extension JVMFunctionBuilder {
    func sequenceAggregate(_ receiverID: ExprID, member: String, id: ExprID) throws -> JVMValue {
        guard let receiverType = program.sema.bindings.exprType(for: receiverID),
              case let .classType(classType) = program.sema.types.kind(of: receiverType),
              let argument = classType.args.first
        else {
            throw fail("JVM Sequence aggregate requires a numeric element type.", id)
        }
        let projection: JVMSequenceAggregateProjection
        let elementType: TypeID?
        switch argument {
        case let .invariant(type), let .out(type), let .in(type):
            projection = .typed
            elementType = type
        case .star:
            projection = .star
            elementType = nil
        }

        let elementKind: JVMSequenceAggregateElementKind
        if let elementType {
            elementKind = JVMSequenceAggregateElementKind(try program.type(elementType))
        } else {
            elementKind = .unsupported
        }
        guard let plan = LeanJVMSequenceAggregatePlanner.plan(
            member: member,
            projection: projection,
            element: elementKind
        ), let elementType else {
            throw fail("JVM Sequence aggregate requires a numeric element type.", id)
        }
        let element = try program.type(elementType)
        let resultType = try program.expressionType(id)
        let plannedResultType = plan.resultType.jvmValueType
        guard resultType == plannedResultType else {
            throw fail("JVM Sequence aggregate result type does not match its type plan.", id)
        }
        let accumulatorType = plan.accumulatorType.jvmValueType
        let sequence = try convert(
            requireValue(receiverID),
            to: .reference("kotlin/sequences/Sequence", nullable: false)
        )
        let iterator = try jdkCall(
            "kotlin/sequences/Sequence", "iterator", [],
            .reference("java/util/Iterator", nullable: false),
            receiver: sequence, interface: true
        )!
        let sum = try zero(accumulatorType)
        let count = plan.usesCounter ? try zero(.int) : nil
        let test = label(), end = label()
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        mark(test)
        let hasNext = try jdkCall("java/util/Iterator", "hasNext", [], .boolean, receiver: iterator, interface: true)!
        instructions.append(.jumpIfFalse(hasNext, end))
        let item = try jdkCall("java/util/Iterator", "next", [], object, receiver: iterator, interface: true)!
        let unboxed = try convert(item, to: element)
        let number = try convert(unboxed, to: accumulatorType)
        let nextSum = try value(accumulatorType)
        instructions.append(.binary(.add, sum, number, nextSum))
        instructions.append(.copy(nextSum, sum))
        if let count {
            let nextCount = try value(.int)
            instructions.append(.binary(.add, count, try constant(.int(1), .int), nextCount))
            instructions.append(.copy(nextCount, count))
        }
        jump(test)
        mark(end)

        guard let count else { return try convert(sum, to: resultType) }
        let result = try value(resultType)
        if plan.emptyAverageIsNaN {
            let empty = try value(.boolean)
            instructions.append(.binary(.equal, count, try constant(.int(0), .int), empty))
            let divide = label(), merge = label()
            instructions.append(.jumpIfFalse(empty, divide))
            instructions.append(.constant(.double(.nan), result))
            jump(merge)
            mark(divide)
            let denominator = try convert(count, to: .double)
            instructions.append(.binary(.divide, sum, denominator, result))
            mark(merge)
        } else {
            let denominator = try convert(count, to: .double)
            instructions.append(.binary(.divide, sum, denominator, result))
        }
        return result
    }
}

extension JVMFunctionBuilder {
    func stringCompanionFormatCall(_ symbolID: SymbolID, receiver: ExprID?, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard let symbol = program.sema.symbols.symbol(symbolID) else { return nil }
        // This helper sits on the common intrinsic path. The interner-ID check
        // is only a cheap prefilter; Lean still performs the authoritative
        // exact-name and exact-owner applicability decision.
        guard symbol.name == program.knownNames.format else { return nil }
        let parentFQName = program.sema.symbols.parentSymbol(for: symbolID)
            .flatMap { program.sema.symbols.symbol($0) }?.fqName ?? []
        let parameters = program.sema.symbols.functionSignature(for: symbolID)?.parameterTypes ?? []
        let usesLocale = if parameters.count == 3 {
            (try? program.type(parameters[0]))?.referenceName == "java/util/Locale"
        } else {
            false
        }
        let formatIndex = usesLocale ? 1 : 0
        // The shared plan covers the format string and its varargs. The JVM's
        // locale overload has one additional leading operand, evaluated first.
        let spreadFlags = args.dropFirst(formatIndex + 1).map(\.isSpread)
        guard let decision = LeanJVMStringFormatPlan.decision(
            symbolName: symbol.name,
            parentFQName: parentFQName,
            argumentCount: max(0, args.count - formatIndex),
            hasReceiver: receiver != nil,
            spreadFlags: spreadFlags,
            knownNames: program.knownNames
        ) else {
            throw fail("Lean JVM String format planner is unavailable.", id)
        }
        guard case let .applicable(steps) = decision else { return nil }

        // Execute only the ordered plan authorized by Lean. In particular,
        // each spread array is copied before any later argument expression runs.
        var localeValue: JVMValue?
        var formatValue: JVMValue?
        var varargInputs: [(JVMValue, Bool)] = []
        var pendingSpreads: [Int: JVMValue] = [:]
        var objectArray: JVMValue?
        var result: JVMValue?

        func varargArgument(_ index: Int) throws -> CallArgument {
            let argumentIndex = formatIndex + 1 + index
            guard args.indices.contains(argumentIndex) else {
                throw fail("Invalid Lean JVM String format argument index.", id)
            }
            return args[argumentIndex]
        }

        for step in steps {
            switch step {
            case .evaluateReceiver:
                guard let receiver else { throw fail("Lean JVM String format plan has no receiver.", id) }
                _ = try expression(receiver, discarded: true)
            case .evaluateFormat:
                guard args.indices.contains(formatIndex) else {
                    throw fail("Lean JVM String format plan has no format argument.", id)
                }
                if usesLocale {
                    localeValue = try requireValue(args[0].expr)
                }
                formatValue = try convert(requireValue(args[formatIndex].expr), to: .string)
            case let .evaluateValue(index):
                let argument = try varargArgument(index)
                let value = try requireValue(argument.expr)
                varargInputs.append((value, false))
            case let .evaluateSpread(index):
                let argument = try varargArgument(index)
                pendingSpreads[index] = try requireValue(argument.expr)
            case let .snapshotSpread(index):
                guard let value = pendingSpreads.removeValue(forKey: index) else {
                    throw fail("Lean JVM String format snapshot has no spread value.", id)
                }
                let snapshot = try textVararg([(value, true)], element: .reference("java/lang/Object", nullable: true))
                varargInputs.append((snapshot, true))
            case .packObjectArray:
                guard pendingSpreads.isEmpty else { throw fail("Lean JVM String format spread value was not snapshotted.", id) }
                objectArray = try textVararg(varargInputs, element: .reference("java/lang/Object", nullable: true))
            case .callJDKFormat:
                guard let formatValue, let objectArray else {
                    throw fail("Lean JVM String format call is missing its inputs.", id)
                }
                var jdkParameters: [JVMValueType] = [.string, .reference("[Ljava/lang/Object;", nullable: false)]
                var jdkArguments = [formatValue, objectArray]
                if usesLocale {
                    guard let localeValue else { throw fail("JVM String format locale is missing.", id) }
                    jdkParameters.insert(.reference("java/util/Locale", nullable: true), at: 0)
                    jdkArguments.insert(localeValue, at: 0)
                }
                result = try jdkCall(
                    "java/lang/String",
                    "format",
                    jdkParameters,
                    .string,
                    arguments: jdkArguments,
                    resolved: program.expressionType(id)
                )
            }
        }
        guard let result else { throw fail("Lean JVM String format plan did not emit a call.", id) }
        return JVMIntrinsicResult(value: result)
    }
}

extension JVMFunctionBuilder {
    func prepareTailrec() throws {
        guard declaration.isTailrec, let functionSymbol else { return }
        let isExtension = program.extensionSymbols.contains(functionSymbol)
        let hasMethod = program.methods[functionSymbol] != nil
        func visit(_ id: ExprID, result: Bool) {
            TailrecPositionWalker.visit(id, in: arena, isValuePosition: result) { candidate in
                guard let node = arena.expr(candidate) else { return }
                let (isSafeCall, memberReceiver): (Bool, ExprID?) = switch node {
                case .safeMemberCall: (true, nil)
                case let .memberCall(receiver, _, _, _, _): (false, receiver)
                default: (false, nil)
                }
                let receiverIsThis = if let memberReceiver, case .thisRef = arena.expr(memberReceiver) {
                    true
                } else {
                    false
                }
                let receiverSymbol = memberReceiver.flatMap { program.sema.bindings.identifierSymbol(for: $0) }
                let receiverBindingMatches = receiverSymbol.map {
                    contextualReceivers[$0]?.slot == thisValue?.slot
                } ?? true
                let input = JVMTailrecCandidateInput(
                    isSelfCall: program.sema.bindings.callBinding(for: candidate)?.chosenCallee == functionSymbol,
                    isExtension: isExtension,
                    isSafeCall: isSafeCall,
                    isMemberCall: memberReceiver != nil,
                    hasMethod: hasMethod,
                    receiverIsThis: receiverIsThis,
                    receiverBindingMatches: receiverBindingMatches
                )
                if LeanParser.isJVMTailrecCandidate(input) { tailrecCalls.insert(candidate) }
            }
        }
        switch declaration.body {
        case let .expr(body, _): visit(body, result: true)
        case let .block(body, _):
            for (index, expression) in body.enumerated() {
                visit(expression, result: reference.result == .unit && index == body.count - 1)
            }
        case .unit: break
        }
        guard !tailrecCalls.isEmpty else { return }
        tailrecParameters = try declaration.valueParams.map { try lookup($0.name).value }
        let entry = label()
        tailrecEntry = entry
        mark(entry)
    }

    func emitTailrec(_ id: ExprID, symbol: SymbolID, dispatch: JVMValue?, prefix: [JVMValue], values: [JVMValue], masks: [UInt32]) throws -> Bool {
        guard tailrecCalls.contains(id), symbol == functionSymbol, let entry = tailrecEntry else { return false }
        let hasOmittedArguments = masks.contains { $0 != 0 }
        let binding = hasOmittedArguments ? program.sema.bindings.callBinding(for: id) : nil
        let defaultOwner = binding.map { program.defaultOwner($0.defaultArgumentOwner ?? symbol) }
        let defaults = JVMTailrecDefaultsInput(
            hasOmittedArguments: hasOmittedArguments,
            hasBinding: binding != nil,
            ownerMatches: defaultOwner == symbol
        )
        guard LeanParser.allowsJVMTailrecDefaults(defaults) else { return false }
        func snapshot(_ source: JVMValue) throws -> JVMValue {
            let result = try value(source.type)
            instructions.append(.copy(source, result))
            return result
        }
        let inputs = try values.map(snapshot)
        let receiver = try prefix.first.map(snapshot)
        let target = try dispatch.map(snapshot)
        if hasOmittedArguments {
            let savedScopes = scopes, savedExtension = extensionValue, savedContexts = contextualReceivers
            scopes = [[:]]
            extensionValue = receiver ?? extensionValue
            if let functionSymbol, let receiver = extensionValue ?? target ?? thisValue {
                contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: functionSymbol)] = receiver
            }
            defer { scopes = savedScopes; extensionValue = savedExtension; contextualReceivers = savedContexts }
            let maskValues = try masks.map { try constant(.int(Int32(bitPattern: $0)), .int) }
            try program.applyDefaults(self, parameters: declaration.valueParams, inputs: inputs, masks: maskValues)
        }
        if let receiver, let extensionValue { instructions.append(.copy(try convert(receiver, to: extensionValue.type), extensionValue)) }
        if let target, let thisValue { instructions.append(.copy(try convert(target, to: thisValue.type), thisValue)) }
        for (source, parameter) in zip(inputs, tailrecParameters) {
            instructions.append(.copy(try convert(source, to: parameter.type), parameter))
        }
        // Constructor arguments may return before their receiver is initialized.
        // Clear those escaping allocations before the verifier sees a backedge.
        if !pendingAllocations.isEmpty { instructions.append(.abandonAllocations(pendingAllocations)) }
        jump(entry)
        return true
    }
}

extension JVMProgramBuilder {
    func rawFunction(_ owner: String, name: String, parameters: [JVMValueType], result: JVMValueType, access: UInt16, locals: [JVMValue], instructions: [JVMInstruction], constructor: Bool = false) -> JVMFunction {
        var function = JVMFunction(reference: JVMFunctionReference(name: name, parameters: parameters, result: result), isPrivate: access & 2 != 0, locals: locals, parameterCount: parameters.count + (access & 8 == 0 ? 1 : 0), instructions: instructions, parameterNames: parameters.indices.map { "p\($0)" }, isInternal: false)
        function.owner = owner; function.access = access; function.isConstructor = constructor; function.isAbstract = access & 0x0400 != 0; function.isSynthetic = true
        return function
    }
    func rawClass(_ name: String, superclass: String = "java/lang/Object", interfaces: [String] = [], access: UInt16 = 0x1030, functions: [JVMFunction] = [], fields: [JVMField] = [], isRuntimeFallback: Bool = false) -> JVMClass {
        var type = JVMClass(name: name, superclass: superclass, interfaces: interfaces, access: access, functions: functions, properties: [])
        type.extraFields = fields
        type.emitMetadata = false
        type.isRuntimeFallback = isRuntimeFallback
        return type
    }
    func fieldInitializingConstructor(_ owner: String, fields: [JVMField], access: UInt16 = 0) -> JVMFunction {
        let receiver = JVMValue(slot: 0, type: .reference(owner, nullable: false))
        var locals = [receiver]
        var instructions: [JVMInstruction] = [.foreignCall(objectConstructor(), receiver: receiver, arguments: [], result: nil)]
        var slot = 1
        for field in fields {
            let parameter = JVMValue(slot: slot, type: field.type)
            slot += field.type.width
            locals.append(parameter)
            instructions.append(.putField(field, receiver, parameter))
        }
        instructions.append(.returnValue(nil))
        return rawFunction(owner, name: "<init>", parameters: fields.map(\.type), result: .unit,
                           access: access, locals: locals, instructions: instructions, constructor: true)
    }

    func objectConstructor() -> JVMForeignMethod {
        JVMForeignMethod.constructor(of: "java/lang/Object")
    }
    func closureClass(_ name: String, captures: [(String, JVMValueType)], inputs: [JVMValueType], result: JVMValueType, helper: JVMFunctionReference, suspend: Bool = false, superclass: String = "java/lang/Object") throws -> JVMClass {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        let receiver = JVMValue(slot: 0, type: .reference(name, nullable: false))
        let fields = captures.map { JVMField(owner: name, name: $0.0, type: $0.1, access: 0x0012) }
        let constructor = fieldInitializingConstructor(name, fields: fields, access: 1)
        let inputs = inputs + (suspend ? [JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)] : [])
        var locals = [receiver], code: [JVMInstruction] = [], args: [JVMValue] = []
        for i in inputs.indices { locals.append(JVMValue(slot: i + 1, type: object)) }
        var slot = inputs.count + 1
        func value(_ type: JVMValueType) -> JVMValue { let v = JVMValue(slot: slot, type: type); slot += type.width; locals.append(v); return v }
        for field in fields { let v = value(field.type); code.append(.getField(field, receiver, v)); args.append(v) }
        for (i, type) in inputs.enumerated() { let v = value(type); code.append(.copy(locals[i + 1], v)); args.append(v) }
        let returned: JVMValue
        if suspend {
            returned = value(object)
            code.append(.call(helper.suspendABI, args, returned))
        } else if result == .unit {
            code.append(.call(helper, args, nil)); returned = value(.reference("kotlin/Unit", nullable: false))
            code.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: returned.type, access: 0x19), returned))
        } else {
            let raw = value(result); code.append(.call(helper, args, raw)); returned = value(object); code.append(.copy(raw, returned))
        }
        code.append(.returnValue(returned))
        let invoke = rawFunction(name, name: "invoke", parameters: Array(repeating: object, count: inputs.count), result: object, access: 0x11, locals: locals, instructions: code)
        return rawClass(name, superclass: superclass, interfaces: ["kotlin/jvm/functions/Function" + String(inputs.count)] + (suspend ? ["kotlin/coroutines/jvm/internal/SuspendFunction"] : []), access: 0x1031, functions: [constructor, invoke], fields: fields)
    }
    func functionRuntime() -> [JVMClass] {
        guard !functionArities.isEmpty, !context.options.stdlibOnly else { return [] }
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        var marker = rawClass("kotlin/Function", access: 0x0601, isRuntimeFallback: true)
        marker.genericSignature = "<R:Ljava/lang/Object;>Ljava/lang/Object;"
        var result = context.jvmImports?.classes[marker.name] == nil ? [marker] : []
        for arity in functionArities.sorted() {
            let name = "kotlin/jvm/functions/Function" + String(arity)
            if context.jvmImports?.classes[name] != nil { continue }
            let names = (0..<arity).map { "P\($0 + 1)" }
            var invoke = rawFunction(name, name: "invoke", parameters: Array(repeating: object, count: arity), result: object, access: 0x0401, locals: [], instructions: [])
            invoke.genericSignature = "(" + names.map { "T" + $0 + ";" }.joined() + ")TR;"
            var type = rawClass(name, interfaces: ["kotlin/Function"], access: 0x0601, functions: [invoke], isRuntimeFallback: true)
            type.genericSignature = "<" + (names + ["R"]).map { $0 + ":Ljava/lang/Object;" }.joined() + ">Ljava/lang/Object;Lkotlin/Function<TR;>;"
            result.append(type)
        }
        if context.jvmImports?.classes["kotlin/Unit"] != nil { return result }
        let name = "kotlin/Unit", unit: JVMValueType = .reference("kotlin/Unit", nullable: false)
        let receiver = JVMValue(slot: 0, type: unit), text = JVMValue(slot: 1, type: .string)
        let constructor = fieldInitializingConstructor(name, fields: [], access: 2)
        let own = JVMForeignMethod.constructor(of: name)
        let field = JVMField(owner: name, name: "INSTANCE", type: unit, access: 0x19)
        let initializer = rawFunction(name, name: "<clinit>", parameters: [], result: .unit, access: 8, locals: [receiver], instructions: [.allocate(name, receiver), .foreignCall(own, receiver: receiver, arguments: [], result: nil), .putStatic(field, receiver), .returnValue(nil)])
        let description = rawFunction(name, name: "toString", parameters: [], result: .string, access: 0x11, locals: [receiver, text], instructions: [.constant(.string("kotlin.Unit"), text), .returnValue(text)])
        var unitClass = rawClass(name, access: 0x31, functions: [constructor, initializer, description], fields: [field], isRuntimeFallback: true)
        unitClass.isObject = true; unitClass.emitMetadata = true
        result.append(unitClass)
        return result
    }
}
