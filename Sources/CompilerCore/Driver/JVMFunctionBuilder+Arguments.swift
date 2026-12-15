import Foundation

extension JVMFunctionBuilder {
    func zero(_ type: JVMValueType) throws -> JVMValue {
        let literal: JVMConstant
        switch type {
        case .long, .ulong: literal = .long(0)
        case .float: literal = .float(0)
        case .double: literal = .double(0)
        case .boolean: literal = .boolean(false)
        case .reference, .string, .unsignedArray: literal = .null
        default: literal = .int(0)
        }
        return try constant(literal, type)
    }

    /// The runtime array component a vararg call must allocate. The erased
    /// descriptor of a generic callee takes Object[], but the invocation
    /// passes the specialized array — String[] for T=String — which the
    /// implementing class's erased-override bridge checkcasts back down.
    func specializedVarargElement(at index: Int, erased: JVMValueType, binding: CallBinding?) throws -> JVMValueType {
        let signature = binding.flatMap { program.sema.symbols.functionSignature(for: $0.chosenCallee) }
        let varargIndexInBounds = signature?.valueParameterIsVararg.indices.contains(index) == true
        let isVararg = varargIndexInBounds && signature?.valueParameterIsVararg[index] == true
        let parameterTypeInBounds = signature?.parameterTypes.indices.contains(index) == true
        func input(substitutionState: LeanBindings.JVMVarargElement.SubstitutionState) -> JVMVarargElementSelectionInput {
            JVMVarargElementSelectionInput(
                hasBinding: binding != nil,
                hasSignature: signature != nil,
                varargIndexInBounds: varargIndexInBounds,
                isVararg: isVararg,
                parameterTypeInBounds: parameterTypeInBounds,
                substitutionState: substitutionState
            )
        }
        func substitutedTypes() -> (declared: TypeID, substituted: TypeID)? {
            guard let binding, let signature, parameterTypeInBounds else { return nil }
            let declared = signature.parameterTypes[index]
            let typeVarBySymbol = program.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            var substitution: [TypeVarID: TypeID] = [:]
            for (symbol, argument) in zip(signature.typeParameterSymbols, binding.substitutedTypeArguments) {
                guard let variable = typeVarBySymbol[symbol] else { continue }
                substitution[variable] = argument
            }
            let substituted = program.sema.types.substituteTypeParameters(in: declared, substitution: substitution, typeVarBySymbol: typeVarBySymbol)
            return (declared, substituted)
        }
        var action = requireLeanResult(LeanParser.jvmVarargElementAction(input(substitutionState: .unknown)))
        var substituted: TypeID?
        if action == .needsSubstitution {
            guard let types = substitutedTypes() else {
                preconditionFailure("Lean requested a JVM vararg substitution with incomplete signature facts.")
            }
            substituted = types.substituted
            let substitutionState: LeanBindings.JVMVarargElement.SubstitutionState =
                types.substituted == types.declared ? .unchanged : .changed
            action = requireLeanResult(LeanParser.jvmVarargElementAction(input(substitutionState: substitutionState)))
        }
        switch action {
        case .erased:
            return try arrayComponent(erased)
        case .specialized:
            guard let substituted else {
                preconditionFailure("Lean selected a missing specialized JVM vararg component.")
            }
            return try JVMClasspathIndex.argumentType(.invariant(substituted), sema: program.sema, ctx: program.context)
        case .needsSubstitution:
            preconditionFailure("Lean repeatedly requested the same JVM vararg substitution.")
        }
    }

    /// Evaluate explicit arguments in source order, then arrange parameter slots.
    /// Missing values are placeholders; the callee's default bridge evaluates
    /// defaults in declaration order after all explicit expressions have run.
    func arguments(
        _ args: [CallArgument],
        binding: CallBinding?,
        parameters: [JVMValueType],
        declarations: [ValueParamDecl]?,
        contextParameterTypes: [JVMValueType] = [],
        id: ExprID? = nil,
        composableParameters: Set<Int> = [],
        importedDefaults: [Bool]? = nil,
        maskBitWidth: Int = 32
    ) throws -> (values: [JVMValue], masks: [UInt32], contextValues: [Int: JVMValue]) {
        let signature = binding.flatMap { program.sema.symbols.functionSignature(for: $0.chosenCallee) }
        let importedFunction = binding.flatMap { context.jvmImports?.methods[$0.chosenCallee]?.kotlinFunction }
        let varargIndex = declarations?.firstIndex(where: \.isVararg)
            ?? signature?.valueParameterIsVararg.firstIndex(of: true)
        let varargElement = try varargIndex.map { try specializedVarargElement(at: $0, erased: parameters[$0], binding: binding) }
        let mappingFacts = args.indices.map { index in
            JVMArgumentMappingFacts(
                contextIndex: binding?.contextParameterArgumentMapping[index],
                parameterIndex: binding?.parameterMapping[index],
                labelParameterIndex: args[index].label.flatMap { label in
                    declarations?.firstIndex { $0.name == label }
                }
            )
        }
        let mappingPlan = LeanParser.jvmArgumentMappingPlan(
            contextParameterCount: contextParameterTypes.count,
            valueParameterCount: parameters.count,
            varargIndex: varargIndex,
            arguments: mappingFacts
        ) ?? fallbackArgumentMappingPlan(
            contextParameterCount: contextParameterTypes.count,
            valueParameterCount: parameters.count,
            varargIndex: varargIndex,
            arguments: mappingFacts
        )
        var supplied: [Int: JVMValue] = [:]
        var suppliedContext: [Int: JVMValue] = [:]
        var varargValues: [(JVMValue, Bool)] = []
        for (i, arg) in args.enumerated() {
            let selection = mappingPlan[i]
            if case let .context(contextIndex) = selection {
                let evaluated = try expression(arg.expr)
                if terminated { throw JVMTerminatedExpression() }
                let source: JVMValue
                if let evaluated { source = evaluated }
                else if try program.expressionType(arg.expr) == .unit {
                    let unit: JVMValueType = .reference("kotlin/Unit", nullable: false)
                    source = try value(unit)
                    instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: unit, access: 0x19), source))
                } else { throw fail("JVM context argument does not produce a value.", arg.expr) }
                suppliedContext[contextIndex] = try convert(source, to: contextParameterTypes[contextIndex])
                continue
            }
            let index: Int
            let isVararg: Bool
            switch selection {
            case let .value(target):
                index = target
                isVararg = false
            case let .vararg(target):
                index = target
                isVararg = true
            case .invalidContext:
                throw fail("Invalid JVM context argument mapping.", id)
            case .invalidValue:
                throw fail("Invalid JVM argument mapping.", id)
            case .context:
                throw fail("Invalid JVM context argument mapping.", id)
            }
            let evaluated: JVMValue?
            let isNullLiteral: Bool
            if case .nullLiteral = arena.expr(arg.expr) {
                isNullLiteral = true
            } else {
                isNullLiteral = false
            }
            let isComposableContent = composableParameters.contains(index)
                || program.sema.composableLambdaExprs.contains(arg.expr)
                    && program.sema.bindings.identifierSymbol(for: arg.expr) == nil
            if !isNullLiteral && isComposableContent {
                evaluated = try composeContent(arg.expr)
            } else if let composer = activeComposer, let importedFunction, importedFunction.hasInlineContextCallback,
                      importedFunction.parameters.indices.contains(index),
                      !importedFunction.parameters[index].isCrossinline, !importedFunction.parameters[index].isNoinline,
                      case .lambdaLiteral = arena.expr(arg.expr) {
                // Inline callbacks are invoked synchronously in the caller's composition.
                evaluated = try closure(arg.expr, capturedComposer: composer)
            } else {
                evaluated = try expression(arg.expr)
            }
            if terminated { throw JVMTerminatedExpression() }
            let sourceValue: JVMValue
            if let evaluated { sourceValue = evaluated }
            else if try program.expressionType(arg.expr) == .unit {
                // Unit-producing calls are values when passed to an object parameter.
                let unit: JVMValueType = .reference("kotlin/Unit", nullable: false)
                sourceValue = try value(unit)
                instructions.append(.getStatic(JVMField(owner: "kotlin/Unit", name: "INSTANCE", type: unit, access: 0x19), sourceValue))
            } else { throw fail("JVM argument does not produce a value.", arg.expr) }
            var source = sourceValue
            if let symbol = binding?.chosenCallee, let signature = program.sema.symbols.functionSignature(for: symbol), signature.parameterTypes.indices.contains(index),
               source.type.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true,
               case let .classType(target) = program.sema.types.kind(of: signature.parameterTypes[index]),
               program.sema.symbols.symbol(target.classSymbol)?.flags.contains(.funInterface) == true,
               TypeCheckHelpers().effectiveSamAbstractMethod(for: target.classSymbol, symbols: program.sema.symbols, types: program.sema.types) != nil {
                source = try adaptSAM(source, target: signature.parameterTypes[index], at: arg.expr)
            }
            if isVararg {
                guard let element = varargElement else { throw fail("Missing JVM vararg component type.", id) }
                let spread = arg.isSpread || arg.label != nil && source.type.referenceName?.hasPrefix("[") == true
                if requireLeanResult(LeanParser.jvmVarargCopiesSpreadArray(spread: spread, componentIsReference: element.referenceName != nil)) {
                    let array = JVMValueType.reference("[" + element.descriptor, nullable: false)
                    let erased = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
                    source = try jdkCall("java/util/Arrays", "copyOf", [erased, .int], erased, arguments: [source, textLength(source)], resolved: array)!
                }
                varargValues.append((source, spread))
                continue
            }
            guard !arg.isSpread else { throw fail("JVM vararg spreading is unsupported.", id) }
            supplied[index] = try convert(source, to: parameters[index])
        }
        var values: [JVMValue] = [], masks = Array(repeating: UInt32(0), count: (parameters.count + maskBitWidth - 1) / maskBitWidth)
        for (i, type) in parameters.enumerated() {
            if i == varargIndex {
                values.append(try textVararg(varargValues, element: varargElement!))
            } else if let value = supplied[i] { values.append(value) }
            else {
                let sourceDefault = declarations.flatMap { $0.indices.contains(i) ? $0[i].hasDefaultValue : nil }
                    ?? (signature.map { $0.valueParameterHasDefaultValues.indices.contains(i) && $0.valueParameterHasDefaultValues[i] } ?? false)
                let importedDefault = importedDefaults?.indices.contains(i) == true && importedDefaults![i]
                guard sourceDefault || importedDefault else { throw fail("Missing JVM argument without a default.", id) }
                masks[i / maskBitWidth] |= UInt32(1) << UInt32(i % maskBitWidth)
                values.append(try zero(type))
            }
        }
        return (values, masks, suppliedContext)
    }

    private func fallbackArgumentMappingPlan(
        contextParameterCount: Int,
        valueParameterCount: Int,
        varargIndex: Int?,
        arguments: [JVMArgumentMappingFacts]
    ) -> [JVMArgumentMappingSelection] {
        var suppliedParameters: Set<Int> = []
        var suppliedContexts: Set<Int> = []
        var positionalCursor = 0
        var result: [JVMArgumentMappingSelection] = []
        result.reserveCapacity(arguments.count)

        for argument in arguments {
            if let contextIndex = argument.contextIndex {
                guard (0 ..< contextParameterCount).contains(contextIndex),
                      suppliedContexts.insert(contextIndex).inserted
                else {
                    result.append(.invalidContext)
                    continue
                }
                result.append(.context(contextIndex))
                continue
            }

            let index: Int
            if let mapped = argument.parameterIndex {
                index = mapped
            } else if let named = argument.labelParameterIndex {
                index = named
            } else if let varargIndex, positionalCursor >= varargIndex {
                index = varargIndex
            } else {
                index = positionalCursor
                positionalCursor += 1
            }
            guard (0 ..< valueParameterCount).contains(index),
                  index == varargIndex || suppliedParameters.insert(index).inserted
            else {
                result.append(.invalidValue)
                continue
            }
            if index == varargIndex {
                result.append(.vararg(index))
            } else {
                positionalCursor = max(positionalCursor, index + 1)
                result.append(.value(index))
            }
        }
        return result
    }

    func maskArguments(_ masks: [UInt32], constructor: Bool) throws -> [JVMValue] {
        try masks.map { try constant(.int(Int32(bitPattern: $0)), .int) } + [constant(.null, .reference(constructor ? "kotlin/jvm/internal/DefaultConstructorMarker" : "java/lang/Object", nullable: true))]
    }

    func sourceCall(_ args: [CallArgument], receiver: ExprID? = nil, receiverValue: JVMValue? = nil, id: ExprID, expectedResult: JVMValueType? = nil) throws -> JVMIntrinsicResult? {
        let binding = program.sema.bindings.callBinding(for: id)
        guard let symbol = binding?.chosenCallee ?? program.sema.bindings.identifierSymbol(for: id) else { return nil }
        if let binding, let metro = try importedMetroCall(binding, id: id) { return metro }
        if let binding, let action = try importedGlanceActivityAction(binding, args: args, id: id) { return action }
        if let binding, let builder = try importedOneTimeWorkRequestBuilder(binding, id: id) { return builder }
        if let binding, let service = try importedContextService(binding, receiver: receiver, receiverValue: receiverValue, id: id) {
            return service
        }
        if let binding, let model = try importedActivityViewModel(binding, args: args, receiver: receiver,
                                                                receiverValue: receiverValue, id: id) {
            return model
        }
        if let binding, let model = try importedHiltViewModel(binding, args: args, expectedResult: expectedResult, id: id) {
            return model
        }
        if let local = program.localFunctions[symbol] {
            return try localFunctionCall(local, symbol: symbol, args: args, receiver: receiver, id: id, expectedResult: expectedResult)
        }
        let reference = program.references[symbol]
        let method: JVMForeignMethod?
        if let _ = reference {
            method = nil
        } else {
            method = program.methods[symbol] ?? context.jvmImports?.method(for: symbol)
        }
        guard reference != nil || method != nil else { return nil }
        if let method, let contract = context.jvmImports?.importedComposeCalls[symbol] {
            return try importedComposeCall(method, contract: contract, args: args, binding: binding,
                                           receiver: receiver, receiverValue: receiverValue, expectedResult: expectedResult, id: id)
        }
        if let method, let signature = method.kotlinFunction, let abi = method.kotlinComposeABI {
            return try metadataComposeCall(method, signature: signature, abi: abi, args: args, binding: binding,
                                           receiver: receiver, receiverValue: receiverValue, expectedResult: expectedResult, id: id)
        }
        let constructor = method?.isConstructor == true
        let plan = method.flatMap { m in program.classes.values.first { $0.name == m.owner } }
        if constructor, plan?.isEnum == true { throw fail("JVM enum constructors can only initialize enum entries.", id) }
        let extensionCall = program.extensionSymbols.contains(symbol) || context.jvmImports?.isExtension(symbol) == true
        let valueCarrierCall = method?.isStatic == true
            && (method?.kotlinFunction?.valueOperatorParameterDescriptors != nil || method?.kotlinFunction?.valueMemberParameterDescriptors != nil)
        var dispatch: JVMValue?, prefix: [JVMValue] = []
        var carrierReceiver: JVMValue?
        if constructor, let plan, plan.isLocalNominal, !plan.captures.isEmpty {
            prefix = try localFunctionCaptureValues(plan.captures)
            if plan.isInner, let outer = plan.outer { prefix.append(try receiverValue ?? receiver.map(requireValue) ?? enclosingInstance(outer)) }
        } else if constructor, let plan, plan.isInner {
            prefix = [try receiverValue ?? receiver.map(requireValue) ?? enclosingInstance(plan.outer!)]
        } else if let method, !method.isStatic && !constructor {
            dispatch = try (receiver != nil || receiverValue != nil) && !extensionCall ? receiverValue ?? requireValue(receiver!) : instance(id)
        } else if let method, method.isStatic, !constructor, !extensionCall,
                  receiverValue == nil, let receiver {
            // A @JvmStatic member invoked through an instance expression owes
            // the receiver's side effects an evaluation even though nothing is
            // passed as the dispatch receiver. A bare class qualifier (`C` in
            // `C.twice(x)`) denotes a type, not a value, so it is not evaluated.
            let isTypeQualifier = program.sema.bindings.identifierSymbol(for: receiver)
                .flatMap { program.sema.symbols.symbol($0)?.kind }
                .map { [.class, .interface, .enumClass, .annotationClass].contains($0) } ?? false
            if !isTypeQualifier {
                let evaluated = try requireValue(receiver)
                if valueCarrierCall { carrierReceiver = evaluated }
            }
        }
        if let method, context.jvmImports?.composeContentSymbols.contains(symbol) == true {
            guard let dispatch, args.count == 1 else { throw fail("Invalid JVM ComposeView.setContent call.", id) }
            let content = try composeContent(args[0].expr)
            instructions.append(.foreignCall(method, receiver: dispatch, arguments: [content], result: nil))
            return JVMIntrinsicResult(value: nil)
        }
        var importedContextCount = 0
        if let method {
            let before = prefix.count
            prefix += try importedContextArguments(binding, method: method, id: id)
            importedContextCount = prefix.count - before
            if valueCarrierCall {
                prefix.append(try receiverValue ?? carrierReceiver ?? receiver.map(requireValue) ?? instance(id))
            }
        }
        if extensionCall {
            let implicit = implicitExtensionReceiver(id)
            guard let value = try receiverValue ?? receiver.map(requireValue) ?? implicit else { throw fail("Missing JVM extension receiver.", id) }
            prefix.append(value)
        }
        let allTypes = reference?.parameters ?? method!.parameters
        let signature = binding.flatMap { program.sema.symbols.functionSignature(for: $0.chosenCallee) }
        let isComposable = program.jvmComposableFunctions.contains(symbol)
            || context.jvmImports?.importedComposableSymbols.contains(symbol) == true
        let composeDefaults = isComposable && (program.sourceParameters[symbol]?.contains(where: \.hasDefaultValue) == true
            || signature?.valueParameterHasDefaultValues.contains(true) == true)
        let composeSuffixCount = JVMCompose.suffix.count + (composeDefaults ? 1 : 0)
        let types = Array(allTypes.dropFirst(prefix.count).dropLast(isComposable ? composeSuffixCount : 0))
        let contextParameterTypes = try (signature?.contextParameterTypes ?? []).map(program.type)
        // `importedContextArguments` already consumed the leading context slots
        // via `prefix` — dropping the full context count again would eat the
        // first value parameters.
        let remainingContext = contextParameterTypes.count - importedContextCount
        guard types.count >= remainingContext, remainingContext >= 0
        else { throw fail("JVM context parameter signature mismatch.", id) }
        let valueTypes = Array(types.dropFirst(remainingContext))
        let defaultSymbol = program.defaultOwner(binding?.defaultArgumentOwner ?? symbol)
        let defaultParameters = program.sourceParameters[defaultSymbol] ?? program.sourceParameters[symbol]
        let importedDefault = context.jvmImports?.importedDefaultMethods[symbol]
        let importedConstructor = context.jvmImports?.importedValueParameterConstructors[symbol]
        let importedConstructorDefault = context.jvmImports?.importedConstructorDefaults[symbol]
        let importedDefaults = importedDefault != nil || importedConstructor?.defaults != nil || importedConstructorDefault != nil
            ? program.sema.symbols.functionSignature(for: symbol)?.valueParameterHasDefaultValues : nil
        let object = constructor ? try value(method!.result) : nil
        // NEW triggers the owner's <clinit> (companion initialization); kotlinc
        // runs it before evaluating constructor arguments. Force it eagerly here
        // and keep the allocation itself after the arguments (below).
        if constructor { instructions.append(.initializeClass(method!.owner)) }
        var composableParameters = context.jvmImports?.importedComposableParameters[symbol] ?? []
        if isComposable, let signature = program.sema.symbols.functionSignature(for: symbol) {
            for (index, parameter) in signature.valueParameterSymbols.enumerated()
                where program.sema.composableFunctionParameters.contains(parameter) {
                composableParameters.insert(index)
            }
        }
        let ordered = try arguments(
            args,
            binding: binding,
            parameters: valueTypes,
            declarations: defaultParameters,
            contextParameterTypes: contextParameterTypes,
            id: id,
            composableParameters: composableParameters,
            importedDefaults: importedDefaults
        )
        for contextIndex in contextParameterTypes.indices.dropFirst(importedContextCount) {
            let contextValue: JVMValue
            if let explicit = ordered.contextValues[contextIndex] {
                contextValue = explicit
            } else if let binding,
                      binding.contextParameterReceiverSymbols.indices.contains(contextIndex),
                      let receiverSymbol = binding.contextParameterReceiverSymbols[contextIndex],
                      let receiver = contextualReceivers[receiverSymbol] {
                contextValue = try convert(receiver, to: contextParameterTypes[contextIndex])
            } else {
                throw fail("Missing JVM context parameter value.", id)
            }
            prefix.append(contextValue)
        }

        var values = try zip(prefix, allTypes).map { try convert($0.0, to: $0.1) } + ordered.values
        let usesDefaults = ordered.masks.contains { $0 != 0 }
        if try emitTailrec(id, symbol: symbol, dispatch: dispatch, prefix: prefix, values: ordered.values, masks: ordered.masks) {
            return JVMIntrinsicResult(value: nil)
        }
        let resultType = try expectedResult ?? program.expressionType(id)
        let physicalResult = reference?.result ?? method!.result
        // A safe Unit call has logical type Unit?, but its ordinary entry
        // still returns void. The safe-call join materializes Unit afterward.
        let result = constructor || physicalResult == .unit || resultType == .unit
            ? nil : try value(foreignResultType(physicalResult, resolved: resultType))
        if isComposable, let method, reference == nil {
            try foreignComposableCall(method: method, symbol: symbol, dispatch: object ?? dispatch,
                                      arguments: values, defaultMask: composeDefaults ? ordered.masks.first : nil,
                                      result: result, at: id)
            return JVMIntrinsicResult(value: try result.map { try convert($0, to: resultType) })
        }
        if let object { instructions.append(.allocate(method!.owner, object)) }
        if let importedConstructor {
            let target = usesDefaults ? importedConstructor.defaults : importedConstructor.bridge
            guard let target else { throw fail("Missing JVM value-parameter constructor bridge.", id) }
            values += usesDefaults ? try maskArguments(ordered.masks, constructor: true)
                : [try constant(.null, .reference("kotlin/jvm/internal/DefaultConstructorMarker", nullable: true))]
            instructions.append(.foreignCall(target, receiver: object, arguments: values, result: nil))
        } else if isComposable, let reference {
            try composableCall(reference, symbol: symbol, arguments: values, result: result,
                               defaults: composeDefaults ? ordered.masks.first : nil, at: id)
        } else if usesDefaults {
            if let importedDefault {
                values += try maskArguments(ordered.masks, constructor: false)
                if let dispatch {
                    values.insert(try convert(dispatch, to: importedDefault.parameters[0]), at: 0)
                } else if values.count < importedDefault.parameters.count {
                    // A @JvmStatic forwarder can use the companion's default helper.
                    let symbols = program.sema.symbols
                    guard let companion = symbols.parentSymbol(for: symbol),
                          let owner = symbols.parentSymbol(for: companion),
                          let receiver = try importedCompanionValue(for: owner) else {
                        throw fail("Missing JVM companion receiver for default arguments.", id)
                    }
                    values.insert(receiver, at: 0)
                }
                instructions.append(.foreignCall(importedDefault, receiver: nil, arguments: values, result: result))
            } else if constructor {
                values += try maskArguments(ordered.masks, constructor: true)
                let params = allTypes + Array(repeating: JVMValueType.int, count: ordered.masks.count) + [.reference("kotlin/jvm/internal/DefaultConstructorMarker", nullable: true)]
                let call = importedConstructorDefault ?? JVMForeignMethod(owner: method!.owner, name: "<init>", descriptor: "(" + params.map(\.descriptor).joined() + ")V", parameters: params, result: method!.result, isStatic: false, isInterface: false, isAbstract: false)
                instructions.append(.foreignCall(call, receiver: object, arguments: values, result: nil))
            } else {
                let target = try program.defaultReference(defaultSymbol)
                values = (dispatch.map { [$0] } ?? []) + values + (try maskArguments(ordered.masks, constructor: false))
                // An inherited default can belong to a generic interface even
                // when the concrete implementation takes primitive arguments.
                guard values.count == target.parameters.count else { throw fail("Invalid JVM default argument count.", id) }
                values = try zip(values, target.parameters).map { try convert($0.0, to: $0.1) }
                instructions.append(.call(target, values, result))
            }
        } else if var method {
            if let receiver, isSuper(receiver) { method = try superMethod(method, receiver: receiver) }
            if let clone = try reifiedClone(of: method, binding: binding, id: id) {
                let receiverArgument = try (object ?? dispatch).map { [try convert($0, to: .reference(method.owner, nullable: false))] } ?? []
                instructions.append(.foreignCall(clone, receiver: nil, arguments: receiverArgument + values, result: result))
            } else {
                var callReceiver = object ?? dispatch
                var callArguments = values
                if method.takesReceiverAsArgument {
                    guard let receiverValue = callReceiver else { throw fail("Missing JVM super-call receiver.", id) }
                    callArguments.insert(try convert(receiverValue, to: method.parameters[0]), at: 0)
                    callReceiver = nil
                }
                instructions.append(.foreignCall(method, receiver: callReceiver, arguments: callArguments, result: result))
            }
        } else if let reference {
            instructions.append(.call(reference, values, result))
        }
        return JVMIntrinsicResult(value: try object ?? result.map { try convert($0, to: resultType) })
    }
}
