
extension CallTypeChecker {
    func markRangeCallBindings(
        _ id: ExprID,
        chosen: SymbolID,
        returnType: TypeID,
        sema: SemaModule
    ) {
        let interner = driver.interner
        let isRangeConstructor: Bool
        let externalLinkName = sema.symbols.externalLinkName(for: chosen)
        if let externalLinkName, !CallLowerer.isSourceBackedLinkName(externalLinkName) {
            isRangeConstructor = [
                "__kk_op_rangeTo",
                "__kk_op_rangeUntil",
                "__kk_op_ulong_rangeUntil",
                "__kk_uint_rangeTo",
                "__kk_ulong_rangeTo",
                "__kk_char_rangeTo",
                "__kk_int_progression_fromClosedRange",
                "__kk_long_progression_fromClosedRange",
                "__kk_uint_progression_fromClosedRange",
                "__kk_ulong_progression_fromClosedRange",
                "__kk_char_progression_fromClosedRange",
            ].contains(externalLinkName)
        } else if let symbol = sema.symbols.symbol(chosen) {
            let name = interner.resolve(symbol.name)
            isRangeConstructor = ["rangeTo", "until", "rangeUntil", "downTo", "step", "fromClosedRange"].contains(name)
                && symbol.fqName.starts(with: KnownCompilerNames(interner: interner).kotlinRangesPackageFQName)
                && driver.helpers.isRangeLikeType(returnType, sema: sema, interner: interner)
        } else {
            isRangeConstructor = false
        }

        guard isRangeConstructor else { return }

        // A resolved call returning a range *interface* produces a heap
        // object — ComparableRange, an anonymous implementation, or a
        // user-defined class — never the opaque runtime range-box handle
        // these marks describe. Leave the value unmarked so `x in` dispatches
        // the object's `contains` instead of a `__kk_*_range_*` bridge that
        // would trap on a non-box handle (KUU-2941).
        if driver.helpers.isRangeInterfaceType(returnType, sema: sema, interner: interner) {
            return
        }

        sema.bindings.markRangeExpr(id)

        if let elementType = driver.helpers.rangeLikeDeclaredElementType(
            for: returnType,
            sema: sema,
            interner: interner
        ), elementType == sema.types.floatType || elementType == sema.types.doubleType {
            sema.bindings.markFloatingPointRangeExpr(id)
            sema.bindings.bindFloatingPointRangeElementType(elementType, forExpr: id)
        }

        if let (_, symbol) = resolveClassTypeSymbol(returnType, sema: sema) {
            let knownNames = KnownCompilerNames(interner: interner)
            switch symbol.name {
            case knownNames.uintRange, knownNames.uintProgression:
                sema.bindings.markUIntRangeExpr(id)
            case knownNames.ulongRange, knownNames.ulongProgression:
                sema.bindings.markULongRangeExpr(id)
            case knownNames.charRange, knownNames.charProgression:
                sema.bindings.markCharRangeExpr(id)
            default:
                break
            }
        }

        if let externalLinkName = sema.symbols.externalLinkName(for: chosen) {
            if externalLinkName == "__kk_uint_rangeTo"
                || externalLinkName == "__kk_uint_progression_fromClosedRange"
                || (externalLinkName == "__kk_op_rangeUntil" && returnType == sema.types.uintType)
            {
                sema.bindings.markUIntRangeExpr(id)
            }
            if externalLinkName == "__kk_char_rangeTo" {
                sema.bindings.markCharRangeExpr(id)
            }
            if externalLinkName == "__kk_ulong_rangeTo"
                || externalLinkName == "__kk_ulong_progression_fromClosedRange"
                || externalLinkName == "__kk_op_ulong_rangeUntil"
                || externalLinkName == "__kk_ulong_rangeTo"
            {
                sema.bindings.markULongRangeExpr(id)
            }
        }
    }

    func markResolvedMemScopedIntrinsic(
        _ id: ExprID, chosen: SymbolID, args: [CallArgument], sema: SemaModule
    ) {
        guard args.count == 1,
              sema.symbols.isSyntheticStubSymbol(chosen),
              sema.symbols.symbol(chosen)?.fqName == ["kotlinx", "cinterop", "memScoped"].map(driver.interner.intern),
              let signature = sema.symbols.functionSignature(for: chosen), signature.receiverType == nil
        else { return }
        // Ordinary resolution owns the declaration. Only the selected shim
        // needs arena lowering and its exception-aware closure convention.
        sema.bindings.markScopeFunctionExpr(id, kind: .scopeMemScoped)
        sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
    }

    /// Wasm can invoke the concrete enum's generated lookup, but does not
    /// yet support this template's runtime lookup with a symbolic enum token.
    func validateWasmEnumTypeArgument(
        _ chosen: SymbolID, resolved: ResolvedCall, range: SourceRange, sema: SemaModule
    ) -> Bool {
        guard driver.compilationContext?.options.target.isWasm == true,
              let intrinsic = sema.wellKnownSymbols.enumIntrinsic(for: chosen),
              intrinsic == .enumValueOf || intrinsic == .enumEntries,
              resolved.substitutedTypeArguments.values.contains(where: {
                  if case .typeParam = sema.types.kind(of: $0) { return true }
                  return false
              })
        else { return true }
        let operation = intrinsic == .enumValueOf ? "enum value lookup" : "enum entries lookup"
        sema.diagnostics.error(
            "KSWIFTK-SEMA-0002",
            "WebAssembly \(operation) requires a concrete enum type argument.",
            range: range
        )
        return false
    }

    func bindCallAndResolveReturnType(
        _ id: ExprID,
        chosen initialCallee: SymbolID,
        resolved: ResolvedCall,
        sema: SemaModule,
        dispatchReceiverSymbol: SymbolID? = nil,
        contextParameterReceiverSymbols: [SymbolID?] = []
    ) -> TypeID {
        let chosen = nullableConsoleCallee(id, chosen: initialCallee, sema: sema)
        if let range = driver.ast.arena.exprRange(id),
           !validateReifiedTypeArguments(
               for: chosen, substitutedTypeArguments: resolved.substitutedTypeArguments,
               range: range, sema: sema
           ) || !validateWasmEnumTypeArgument(chosen, resolved: resolved, range: range, sema: sema)
        {
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        bindResolvedFunctionValueSamArguments(id, chosen: chosen, resolved: resolved, sema: sema)
        let resolvedDispatchReceiver = dispatchReceiverSymbol
            ?? importedObjectDispatchReceiverSymbol(for: id, callee: chosen, sema: sema)
        sema.bindings.bindCall(
            id,
            binding: CallBinding(
                chosenCallee: chosen,
                substitutedTypeArguments: resolved.substitutedTypeArguments
                    .sorted(by: { $0.key.rawValue < $1.key.rawValue })
                    .map(\.value),
                parameterMapping: resolved.parameterMapping,
                contextParameterArgumentMapping: resolved.contextParameterArgumentMapping,
                defaultArgumentOwner: resolved.defaultArgumentOwner,
                dispatchReceiverSymbol: resolvedDispatchReceiver,
                contextParameterReceiverSymbols: contextParameterReceiverSymbols
            )
        )
        sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        switch sema.wellKnownSymbols.enumIntrinsic(for: chosen) {
        case .enumValues:
            sema.bindings.markStdlibSpecialCallExpr(id, kind: .enumValues)
            sema.bindings.markCollectionExpr(id)
        case .enumEntries:
            sema.bindings.markStdlibSpecialCallExpr(id, kind: .enumEntries)
            sema.bindings.markCollectionExpr(id)
        default:
            break
        }
        maybeRecordPowerAssertCall(callExprID: id, chosenCallee: chosen, sema: sema)
        if sema.symbols.symbol(chosen)?.fqName == ["kotlin", "reflect", "full", "findAnnotation"].map(driver.interner.intern),
           let searchType = sema.bindings.callBindings[id]?.substitutedTypeArguments.first {
            sema.bindings.bindFindAnnotationSearchType(id, type: searchType)
        }
        if sema.symbols.externalLinkName(for: chosen) == "__kk_string_split" {
            sema.bindings.markCollectionExpr(id)
        }
        let returnType: TypeID
        if let signature = sema.symbols.functionSignature(for: chosen) {
            let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            if let receiverType = signature.receiverType,
               case let .memberCall(receiver, _, _, _, _) = driver.ast.arena.expr(id),
               let sourceType = sema.bindings.exprType(for: receiver),
               sema.types.makeNonNullable(sourceType) == sema.types.unitType
            {
                let targetType = sema.types.substituteTypeParameters(
                    in: receiverType, substitution: resolved.substitutedTypeArguments,
                    typeVarBySymbol: typeVarBySymbol
                )
                driver.recordPlatformNullAssertion(
                    receiver, sourceType: sourceType, targetType: targetType,
                    declaredParameterType: receiverType
                )
            }
            let arguments: [CallArgument]
            switch driver.ast.arena.expr(id) {
            case let .call(_, _, args, _), let .memberCall(_, _, _, args, _),
                 let .safeMemberCall(_, _, _, args, _):
                arguments = args
            case let .binary(_, _, rhs, _):
                arguments = [CallArgument(expr: rhs)]
            default:
                arguments = []
            }
            // Unqualified extension calls need the same pin/finally lowering
            // as explicit receiver calls. Match the resolved intrinsic so user
            // functions with this name retain ordinary call semantics.
            if arguments.count == 1,
               let symbol = sema.symbols.symbol(chosen),
               symbol.flags.contains(.synthetic),
               symbol.fqName == ["kotlinx", "cinterop", "usePinned"].map(driver.interner.intern)
            {
                sema.bindings.markScopeFunctionExpr(id, kind: .scopeUsePinned)
                sema.bindings.markCollectionHOFLambdaExpr(arguments[0].expr)
            }
            markResolvedMemScopedIntrinsic(id, chosen: chosen, args: arguments, sema: sema)
            for (index, argument) in arguments.enumerated() where !argument.isSpread {
                guard let parameterIndex = resolved.parameterMapping[index],
                      signature.parameterTypes.indices.contains(parameterIndex),
                      let sourceType = sema.bindings.exprType(for: argument.expr)
                else { continue }
                let targetType = sema.types.substituteTypeParameters(
                    in: signature.parameterTypes[parameterIndex],
                    substitution: resolved.substitutedTypeArguments,
                    typeVarBySymbol: typeVarBySymbol
                )
                driver.recordGenericCallConsumer(
                    argument.expr, type: signature.parameterTypes[parameterIndex]
                )
                driver.recordPlatformNullAssertion(
                    argument.expr, sourceType: sourceType, targetType: targetType,
                    declaredParameterType: signature.parameterTypes[parameterIndex]
                )
            }
            returnType = sema.types.substituteTypeParameters(
                in: signature.returnType,
                substitution: resolved.substitutedTypeArguments,
                typeVarBySymbol: typeVarBySymbol
            )
        } else {
            returnType = sema.types.anyType
        }
        markRangeCallBindings(id, chosen: chosen, returnType: returnType, sema: sema)
        return returnType
    }

    func importedObjectDispatchReceiverSymbol(
        for expression: ExprID,
        callee: SymbolID,
        sema: SemaModule
    ) -> SymbolID? {
        guard let symbol = sema.symbols.symbol(callee),
              let range = driver.ast.arena.exprRange(expression),
              let file = driver.ast.file(for: range.start.file)
        else {
            return nil
        }
        let sourceName: InternedString?
        switch driver.ast.arena.expr(expression) {
        case let .call(calleeExpr, _, _, _):
            if case let .nameRef(name, _) = driver.ast.arena.expr(calleeExpr) {
                sourceName = name
            } else {
                sourceName = nil
            }
        case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
            sourceName = name
        default:
            sourceName = nil
        }
        guard let sourceName else { return nil }

        let accessorProperty = sema.symbols.accessorOwnerProperty(for: callee)
            ?? sema.symbols.parentSymbol(for: callee).flatMap { parent in
                sema.symbols.symbol(parent)?.kind == .property ? parent : nil
            }
        let importedMemberName = accessorProperty.flatMap { sema.symbols.symbol($0)?.name } ?? symbol.name
        let dispatchOwner = sema.symbols.memberExtensionOwnerSymbol(for: callee)
            ?? accessorProperty.flatMap { sema.symbols.parentSymbol(for: $0) }
            ?? sema.symbols.parentSymbol(for: callee)
        guard let dispatchOwner,
              let ownerInfo = sema.symbols.symbol(dispatchOwner),
              ownerInfo.kind == .class || ownerInfo.kind == .interface || ownerInfo.kind == .object
        else {
            return nil
        }

        // A wildcard import of a JDK static facade (`import java.lang.Math.*`)
        // contributes the facade object's members at wildcard priority, so it
        // must also supply the object dispatch receiver (KUU-4008).
        for importDecl in file.imports where importDecl.isWildcard
            || ((importDecl.alias ?? importDecl.path.last) == sourceName
                && importDecl.path.last == importedMemberName)
        {
            let ownerPath: [InternedString]
            if importDecl.isWildcard {
                ownerPath = importDecl.path
            } else {
                ownerPath = Array(importDecl.path.dropLast())
            }
            let importedObjects = sema.symbols.lookupAll(fqName: ownerPath)
            if let object = importedObjects.first(where: { object in
                sema.symbols.symbol(object)?.kind == .object
                    && sema.types.isNominalSubtypeSymbol(object, of: dispatchOwner)
            }) {
                return object
            }
        }
        return nil
    }

    /// Native console metadata retains a String-specialized overload. Java
    /// platform Strings must use its nullable Any? sibling so printing an empty
    /// peek does not introduce a non-null parameter assertion.
    private func nullableConsoleCallee(_ id: ExprID, chosen: SymbolID, sema: SemaModule) -> SymbolID {
        guard let symbol = sema.symbols.symbol(chosen),
              symbol.fqName.count == 3,
              Array(symbol.fqName.prefix(2)) == ["kotlin", "io"].map(driver.interner.intern),
              ["print", "println"].map(driver.interner.intern).contains(symbol.name),
              let signature = sema.symbols.functionSignature(for: chosen),
              signature.parameterTypes == [sema.types.stringType]
        else { return chosen }
        let bundled = sema.symbols.sourceFileID(for: chosen).flatMap {
            driver.sourceManager?.origin(of: $0)?.isBundledStdlib
        } == true
        guard bundled || symbol.flags.contains(.importedLibrary) || symbol.flags.contains(.synthetic)
        else { return chosen }
        let arguments: [CallArgument]
        switch driver.ast.arena.expr(id) {
        case let .call(_, _, args, _), let .memberCall(_, _, _, args, _): arguments = args
        default: return chosen
        }
        guard arguments.count == 1,
              let type = sema.bindings.exprType(for: arguments[0].expr),
              sema.types.isString(type), sema.types.nullability(of: type) == .platformType
        else { return chosen }
        guard let nullableCallee = sema.symbols.lookupAll(fqName: symbol.fqName).first(where: {
            sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.nullableAnyType]
        }) else { return chosen }
        sema.bindings.bindPlatformNullAssertion(arguments[0].expr, targetType: nil)
        return nullableCallee
    }

    enum CallableValueArityPolicy {
        case receiverNeverExplicit
        case receiverOptionallyExplicit
        case receiverExplicitOrMemberDispatch(TypeID)
        case receiverRequiredExplicit
        case receiverMustBePresent
    }

    func inferCallableValueInvocation(
        _ id: ExprID,
        calleeType: TypeID,
        callableTarget: CallableTarget?,
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        arityPolicy: CallableValueArityPolicy = .receiverNeverExplicit,
        extensionCallableExpr: ExprID? = nil,
        safeCall: Bool = false,
        calleeValueExpr: ExprID? = nil
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        let nonNullCalleeType = sema.types.makeNonNullable(calleeType)
        let functionType: FunctionType
        switch sema.types.kind(of: nonNullCalleeType) {
        case let .functionType(type):
            functionType = type
        case .intersection, .typeParam:
            guard let structuralFunction = sema.types.uniqueStructuralFunctionType(for: nonNullCalleeType) else {
                return nil
            }
            functionType = structuralFunction
        case let .classType(classType):
            guard case .receiverMustBePresent = arityPolicy,
                  sema.symbols.inheritsExtensionFunctionTypeSupertype(classType.classSymbol)
            else {
                return nil
            }
            let nominalFunction = sema.types.nominalFunctionType(for: nonNullCalleeType)
                ?? [false, true].lazy.compactMap { isSuspend in
                    sema.types.inheritedFunctionInterfaceClassType(
                        of: classType,
                        arity: argTypes.count,
                        isSuspend: isSuspend
                    ).flatMap { interfaceType in
                        sema.types.nominalFunctionType(for: sema.types.make(.classType(interfaceType)))
                    }
                }.first
            guard let nominalFunction,
                  let receiver = nominalFunction.params.first
            else {
                return nil
            }
            functionType = FunctionType(
                contextReceivers: nominalFunction.contextReceivers,
                receiver: receiver,
                params: Array(nominalFunction.params.dropFirst()),
                returnType: nominalFunction.returnType,
                isSuspend: nominalFunction.isSuspend,
                nullability: nominalFunction.nullability,
                throws: nominalFunction.throws
            )
        default:
            return nil
        }
        // Kotlin requires `?.invoke`/`!!` to invoke a possibly-null function
        // value — `f()` on `f: (() -> Unit)?`, or `c(t)`/`c.invoke(t)` on
        // `c: F` where `F : ((T) -> R)?`, is an unsafe call even though the
        // structural function type resolves through the bound (KUU-4138).
        // Safe-call callers pass `safeCall`, `!!` presents the callee
        // non-null, and a stable `!= null` narrowing leaves a non-null flow
        // fact on the callee's reference; everything else reaching this
        // point with a null-capable callee is the unsafe form kotlinc
        // rejects.
        if !safeCall,
           sema.types.canHoldNull(calleeType),
           !hasNonNullCalleeFlowFact(
               calleeValueExpr: calleeValueExpr,
               callableTarget: callableTarget,
               locals: locals,
               ctx: ctx
           )
        {
            let explicitInvoke = if case let .memberCall(_, memberName, _, _, _) = ast.arena.expr(id) {
                memberName == ctx.interner.intern("invoke")
            } else {
                false
            }
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0026",
                explicitInvoke
                    ? "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver."
                    : "Reference has a nullable type '\(calleeTypeDisplayName(calleeType, ctx: ctx))'. Use explicit '?.invoke' to make a function-like call instead.",
                range: range
            )
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        let contextTypes = functionType.contextReceivers
        let availableContextTypes = ctx.contextReceiverTypes
            + ctx.implicitReceiverStack.map(\.type)
            + ctx.outerReceiverTypes.map(\.type)
            + (ctx.implicitReceiverType.map { [$0] } ?? [])
            + ctx.implicitReceiverMemberLookupEntries().map(\.type)
        func hasImplicitContextValues() -> Bool {
            contextTypes.allSatisfy { requiredType in
                if sema.types.typeContainsAnyTypeParam(requiredType) {
                    return !availableContextTypes.isEmpty
                }
                return availableContextTypes.contains { availableType in
                    sema.types.isSubtype(
                        sema.types.makeNonNullable(availableType),
                        sema.types.makeNonNullable(requiredType)
                    )
                }
            }
        }
        func hasImplicitReceiverValue() -> Bool {
            guard let requiredReceiver = functionType.receiver else { return true }
            if let thisLocal = locals[ctx.interner.intern("this")],
               sema.types.isSubtype(thisLocal.type, requiredReceiver)
            {
                return true
            }
            if let activeReceiver = ctx.implicitReceiverType,
               sema.types.isSubtype(activeReceiver, requiredReceiver)
            {
                return true
            }
            if ctx.implicitReceiverStack.contains(where: {
                sema.types.isSubtype($0.type, requiredReceiver)
            }) {
                return true
            }
            return ctx.outerReceiverTypes.reversed().first(where: {
                sema.types.isSubtype($0.type, requiredReceiver)
            })?.symbol != nil
        }
        func receiverOffset(for argumentCount: Int) -> Int? {
            switch arityPolicy {
            case .receiverNeverExplicit:
                return functionType.receiver == nil || hasImplicitReceiverValue() ? 0 : nil
            case .receiverOptionallyExplicit:
                guard functionType.receiver != nil else { return 0 }
                if argumentCount == functionType.params.count + 1 { return 1 }
                if argumentCount == functionType.params.count {
                    return hasImplicitReceiverValue() ? 0 : nil
                }
                return nil
            case let .receiverExplicitOrMemberDispatch(dispatchReceiverType):
                guard let functionReceiver = functionType.receiver else {
                    return argumentCount == functionType.params.count ? 0 : nil
                }
                if argumentCount == functionType.params.count + 1 { return 1 }
                guard argumentCount == functionType.params.count,
                      sema.types.isSubtype(
                          sema.types.makeNonNullable(dispatchReceiverType),
                          functionReceiver
                      )
                else {
                    return nil
                }
                return 0
            case .receiverRequiredExplicit:
                return functionType.receiver == nil ? 0 : 1
            case .receiverMustBePresent:
                guard functionType.receiver != nil else { return nil }
                return 1
            }
        }
        func argumentsMatch(contextArgumentCount: Int, receiverOffset: Int) -> Bool {
            guard contextArgumentCount + receiverOffset + functionType.params.count == argTypes.count else {
                return false
            }
            func contextArgumentMatches(at index: Int, expected: TypeID) -> Bool {
                let expression = args[index].expr
                let actual = argTypes[index]
                if isLambdaOrCallableRefArg(expression, ast: ast)
                    || integerLiteralFitsParameter(expression, parameterType: expected, ctx: ctx)
                    || sema.types.typeContainsAnyTypeParam(actual)
                    || sema.types.typeContainsAnyTypeParam(expected)
                {
                    return true
                }
                return sema.types.isSubtype(
                    sema.types.makeNonNullable(actual),
                    sema.types.makeNonNullable(expected)
                )
            }
            for index in 0 ..< contextArgumentCount
                where !contextArgumentMatches(at: index, expected: contextTypes[index])
            {
                return false
            }
            return true
        }
        let layout: (contextArgumentCount: Int, receiverOffset: Int)? = {
            if !contextTypes.isEmpty,
               argTypes.count >= contextTypes.count,
               let offset = receiverOffset(for: argTypes.count - contextTypes.count),
               argumentsMatch(contextArgumentCount: contextTypes.count, receiverOffset: offset)
            {
                return (contextTypes.count, offset)
            }
            guard hasImplicitContextValues(),
                  let offset = receiverOffset(for: argTypes.count),
                  argumentsMatch(contextArgumentCount: 0, receiverOffset: offset)
            else {
                return nil
            }
            return (0, offset)
        }()
        func receiverOffsetCandidates() -> [Int] {
            switch arityPolicy {
            case .receiverNeverExplicit:
                return functionType.receiver == nil || hasImplicitReceiverValue() ? [0] : []
            case .receiverOptionallyExplicit:
                guard functionType.receiver != nil else { return [0] }
                return hasImplicitReceiverValue() ? [0, 1] : [1]
            case let .receiverExplicitOrMemberDispatch(dispatchReceiverType):
                guard let functionReceiver = functionType.receiver else { return [0] }
                return sema.types.isSubtype(
                    sema.types.makeNonNullable(dispatchReceiverType), functionReceiver
                ) ? [0, 1] : [1]
            case .receiverRequiredExplicit:
                return functionType.receiver == nil ? [0] : [1]
            case .receiverMustBePresent:
                return functionType.receiver != nil ? [1] : []
            }
        }
        func missingCallableValueParameterName() -> String? {
            let offsets = receiverOffsetCandidates()
            var interpretations: [(contextCount: Int, offset: Int)] = []
            if !contextTypes.isEmpty, argTypes.count >= contextTypes.count {
                interpretations += offsets.map { (contextTypes.count, $0) }
            }
            if hasImplicitContextValues() {
                interpretations += offsets.map { (0, $0) }
            }
            guard !interpretations.isEmpty,
                  interpretations.allSatisfy({
                      $0.contextCount + $0.offset + functionType.params.count > argTypes.count
                  })
            else {
                return nil
            }
            let best = interpretations[0]
            let missingIndex = argTypes.count - best.contextCount - best.offset
            if missingIndex >= 0,
               case let .symbol(symbol) = callableTarget,
               let signature = sema.symbols.functionSignature(for: symbol),
               signature.valueParameterSymbols.count == functionType.params.count,
               let referenced = sema.symbols.symbol(signature.valueParameterSymbols[missingIndex])?.name,
               referenced != .invalid
            {
                let name = driver.interner.resolve(referenced)
                if !name.isEmpty {
                    return name
                }
            }
            let receiverSlotCount = functionType.receiver != nil ? 1 : 0
            let ordinal: Int
            if missingIndex >= 0 {
                ordinal = contextTypes.count + receiverSlotCount + missingIndex + 1
            } else {
                ordinal = contextTypes.count + 1
            }
            return "p\(ordinal)"
        }
        guard !args.contains(where: { $0.label != nil || $0.isSpread }) else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0002",
                "No viable overload found for call.",
                range: range
            )
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        guard let layout else {
            if let parameterName = missingCallableValueParameterName() {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0480",
                    "No value passed for parameter '\(parameterName)'.",
                    range: range
                )
            } else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0002",
                    "No viable overload found for call.",
                    range: range
                )
            }
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        let contextArgumentCount = layout.contextArgumentCount
        let receiverArgOffset = layout.receiverOffset
        var parameterMapping: [Int: Int] = [:]
        func contextualizedArgumentType(at index: Int, parameterType: TypeID) -> TypeID {
            guard isLambdaOrCallableRefArg(args[index].expr, ast: ast)
                || integerLiteralFitsParameter(args[index].expr, parameterType: parameterType, ctx: ctx) else {
                return argTypes[index]
            }
            return driver.inferExpr(args[index].expr, ctx: ctx, locals: &locals, expectedType: parameterType)
        }
        for contextIndex in 0 ..< contextArgumentCount {
            let argumentType = contextualizedArgumentType(at: contextIndex, parameterType: contextTypes[contextIndex])
            emitCallableValueArgumentConstraint(
                left: argumentType,
                right: contextTypes[contextIndex],
                range: ast.arena.exprRange(args[contextIndex].expr) ?? range,
                ctx: ctx
            )
        }
        if receiverArgOffset == 1, let receiverType = functionType.receiver {
            let receiverIndex = contextArgumentCount
            let argumentType = contextualizedArgumentType(at: receiverIndex, parameterType: receiverType)
            // Safe receiver invocation checks null before entering the call.
            // An assertion on the receiver expression would run before that branch.
            if case .safeMemberCall = ast.arena.expr(id) {} else {
                driver.recordPlatformNullAssertion(args[receiverIndex].expr, sourceType: argumentType, targetType: receiverType)
            }
            emitCallableValueArgumentConstraint(
                left: argumentType,
                right: receiverType,
                range: ast.arena.exprRange(args[receiverIndex].expr) ?? range,
                ctx: ctx
            )
        }
        for paramIndex in functionType.params.indices {
            let argIndex = paramIndex + receiverArgOffset + contextArgumentCount
            parameterMapping[argIndex] = paramIndex
            let argumentType = contextualizedArgumentType(at: argIndex, parameterType: functionType.params[paramIndex])
            driver.recordGenericCallConsumer(args[argIndex].expr, type: functionType.params[paramIndex])
            driver.recordPlatformNullAssertion(args[argIndex].expr, sourceType: argumentType,
                                               targetType: functionType.params[paramIndex])
            emitCallableValueArgumentConstraint(
                left: argumentType,
                right: functionType.params[paramIndex],
                range: ast.arena.exprRange(args[argIndex].expr) ?? range,
                ctx: ctx
            )
        }
        if let expectedType {
            // An elvis branch only needs its non-null view to fit the
            // expected type, so the call result may stay nullable:
            // `f() ?: d` accepts `f: () -> T?` under expected `T` (KUU-4354).
            let branchExpectedType = ctx.isElvisBranchExpectedTypeHint
                ? sema.types.makeNullable(expectedType)
                : expectedType
            driver.emitSubtypeConstraint(
                left: functionType.returnType,
                right: branchExpectedType,
                range: range,
                solver: ConstraintSolver(),
                sema: sema,
                diagnostics: ctx.sema.diagnostics
            )
        }
        let callableValueFunctionType: TypeID = if case .functionType = sema.types.kind(of: nonNullCalleeType) {
            nonNullCalleeType
        } else {
            sema.types.make(.functionType(functionType))
        }
        // A bare receiver-function call in an escaping lambda reads an outer
        // `this` even when its body contains no ordinary member reference.
        // Record that value so capture analysis retains it and KIR supplies it.
        if receiverArgOffset == 0, let requiredReceiver = functionType.receiver,
           case .call = ast.arena.expr(id) {
            let localThis = locals[ctx.interner.intern("this")].flatMap { local in
                sema.types.isSubtype(local.type, requiredReceiver) ? local.symbol : nil
            }
            let receiverSymbol = localThis
                ?? ctx.implicitReceiverStack.reversed().first(where: {
                    sema.types.isSubtype($0.type, requiredReceiver)
                })?.symbol
                ?? ctx.outerReceiverTypes.reversed().first(where: {
                    sema.types.isSubtype($0.type, requiredReceiver)
                })?.symbol
            if let receiverSymbol {
                sema.bindings.markImplicitExtensionReceiver(id, symbol: receiverSymbol)
            }
        }
        // When every context argument is implicit, pin down which receiver
        // tower entry supplies each `contextReceivers` slot — the same
        // resolution a direct call's `contextParameterReceiverSymbols` gets.
        // Without it, lowering sees only the innermost implicit receiver and
        // drops context arguments of other types (KUU-3897).
        let callableContextReceiverSymbols: [SymbolID?] = contextArgumentCount == 0
            ? contextParameterReceiverSymbols(
                contextParameterTypes: contextTypes,
                typeParameterSymbols: [],
                substitution: [:],
                ctx: ctx
            )
            : []
        sema.bindings.bindCallableValueCall(
            id,
            binding: CallableValueCallBinding(
                target: callableTarget,
                functionType: callableValueFunctionType,
                parameterMapping: parameterMapping,
                extensionCallableExpr: extensionCallableExpr,
                contextArgumentCount: contextArgumentCount,
                receiverArgumentOffset: receiverArgOffset,
                contextReceiverSymbols: callableContextReceiverSymbols
            )
        )
        if let callableTarget {
            sema.bindings.bindCallableTarget(id, target: callableTarget)
        }
        sema.bindings.bindExprType(id, type: functionType.returnType)
        return functionType.returnType
    }

    // The structural invoke member cannot be called through a nullable
    // receiver that has no non-null flow fact. A visible ordinary extension
    // can nevertheless accept that receiver. Probe actual argument/receiver
    // applicability before the structural invocation emits its diagnostic.
    // Keep contextual argument and builder inference handling with the
    // original path until their normal applicability can be probed.
    func hasApplicableExtensionForUnsafeStructuralInvoke(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        argTypes: [TypeID],
        locals: LocalBindings
    ) -> Bool {
        guard !request.safeCall,
              request.ctx.builderInference == nil,
              request.sema.types.canHoldNull(receiverType),
              !hasNonNullCalleeFlowFact(
                  calleeValueExpr: request.receiverID,
                  callableTarget: driver.helpers.callableTargetForCalleeExpr(
                      request.receiverID, sema: request.sema
                  ),
                  locals: locals,
                  ctx: request.ctx
              ),
              !request.args.contains(where: {
                  $0.isTrailingLambda
                      || isLambdaOrCallableRefArg($0.expr, ast: request.ast)
                      || request.ast.arena.isAnonymousFunction($0.expr)
                      || isInferableNestedCallExpr($0.expr, ast: request.ast)
              }),
              !argTypes.contains(where: { typeContainsErrorType($0, sema: request.sema) })
        else { return false }

        let candidates = request.ctx.scope.lookupMergingChain(request.calleeName).filter {
            isScopeExtensionCandidate($0, ctx: request.ctx)
                && !request.ctx.isCandidateBlockedByDslMarker($0)
                && !request.ctx.isImportedSymbolShadowedBySource($0)
                && !isHiddenByDeprecationOrVersionAnnotation($0, symbols: request.sema.symbols)
        }
        let visible = request.ctx.filterByVisibility(candidates).visible
        guard !visible.isEmpty else { return false }
        let call = preparedResolverCall(
            candidates: visible, args: request.args, argTypes: argTypes,
            range: request.range, calleeName: request.calleeName,
            explicitTypeArgs: request.explicitTypeArgs, ctx: request.ctx
        )
        let viable = Set(request.ctx.resolver.probeCall(
            candidates: visible, call: call, expectedType: request.expectedType,
            implicitReceiverType: receiverType, ctx: request.sema
        ).viableCandidates.map(\.symbol))
        return !request.ctx.valueScopeLookup(request.calleeName, matching: viable.contains).matches.isEmpty
    }

    private func hasNonNullCalleeFlowFact(
        calleeValueExpr: ExprID?,
        callableTarget: CallableTarget?,
        locals: LocalBindings,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let state = ctx.flowState.includingMembers(from: locals)
        if let calleeValueExpr,
           let reference = ctx.dataFlow.resolveStableReference(
               calleeValueExpr, locals: locals, ast: ctx.ast, sema: sema, interner: ctx.interner
           ), reference.isStable,
           let flow = state[reference.symbol]
        {
            return flow.isStable && flow.nullability == .nonNull
        }
        let targetSymbol: SymbolID? = switch callableTarget {
        case let .localValue(symbol), let .symbol(symbol): symbol
        case nil: nil
        }
        guard let targetSymbol,
              let flow = state[DataFlowReference(root: targetSymbol)]
        else {
            return false
        }
        return flow.isStable && flow.nullability == .nonNull
    }

    private func calleeTypeDisplayName(_ type: TypeID, ctx: TypeInferenceContext) -> String {
        if case .functionType = ctx.sema.types.kind(of: type) {
            return ctx.sema.types.renderType(type)
        }
        return ctx.sema.types.displayName(of: type, symbols: ctx.sema.symbols, interner: ctx.interner)
    }

    private func emitCallableValueArgumentConstraint(
        left: TypeID,
        right: TypeID,
        range: SourceRange?,
        ctx: TypeInferenceContext
    ) {
        let sema = ctx.sema
        var argumentType = left
        var parameterType = right
        if let session = ctx.builderInference, !session.isFinalized,
           session.mentionsVariable(left, types: sema.types)
               || session.mentionsVariable(right, types: sema.types)
        {
            session.constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                subtype: left, supertype: right,
                typeVarBySymbol: session.typeVarBySymbol, typeSystem: sema.types,
                blameRange: range
            ))
            let solution = ConstraintSolver().solve(
                vars: ctx.resolver.usedTypeVariables(from: session.constraints),
                constraints: session.constraints, typeSystem: sema.types
            )
            if solution.isSuccess {
                argumentType = sema.types.substituteTypeParameters(
                    in: left, substitution: solution.substitution, typeVarBySymbol: session.typeVarBySymbol
                )
                parameterType = sema.types.substituteTypeParameters(
                    in: right, substitution: solution.substitution, typeVarBySymbol: session.typeVarBySymbol
                )
            }
        }
        argumentType = sema.types.functionArgumentConversionType(
            from: argumentType,
            to: parameterType
        ) ?? argumentType
        driver.emitSubtypeConstraint(
            left: argumentType, right: parameterType, range: range,
            solver: ConstraintSolver(), sema: sema, diagnostics: sema.diagnostics,
            diagnosticCode: "KSWIFTK-SEMA-0473",
            failureMessage: "Argument type mismatch."
        )
    }

    func inferFunctionTypeOrError(from type: TypeID, sema: SemaModule) -> TypeID? {
        let nonNullType = sema.types.makeNonNullable(type)
        guard case .functionType = sema.types.kind(of: nonNullType) else {
            return nil
        }
        return nonNullType
    }

    /// A known lexical receiver-function value belongs to the ordinary call
    /// tower before legacy member recovery tries to infer a contextual lambda.
    /// Only inspect argument types already available without inference.
    func prefersOrdinaryLocalExtensionCallable(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: LocalBindings
    ) -> Bool {
        let sema = request.sema
        guard request.explicitTypeArgs.isEmpty,
              !request.args.isEmpty || request.ast.arena.isExplicitCall(request.id),
              let local = locals[request.calleeName], local.isInitialized,
              let symbol = sema.symbols.symbol(local.symbol),
              symbol.kind == .local || symbol.kind == .valueParameter,
              case let .functionType(function) = sema.types.kind(of: local.type),
              let declaredReceiver = function.receiver,
              sema.types.isSubtype(
                  request.safeCall ? sema.types.makeNonNullable(receiverType) : receiverType,
                  declaredReceiver
              )
        else { return false }
        if case .superRef = request.ast.arena.expr(request.receiverID) { return false }
        var argumentTypes: [TypeID] = []
        for (index, argument) in request.args.enumerated() {
            switch request.ast.arena.expr(argument.expr) {
            case let .lambdaLiteral(parameters, _, _, _):
                // Arity alone cannot establish applicability when the lambda
                // explicitly declares a different input type.
                if request.ast.arena.lambdaParamTypeRefs(for: argument.expr)?.contains(where: { $0 != nil }) == true {
                    guard function.params.indices.contains(index),
                          let callback = callableArgumentFunctionType(function.params[index], ctx: request.ctx),
                          callback.params.count == parameters.count,
                          let annotations = driver.exprChecker.resolveLambdaParamAnnotations(
                              argument.expr, ctx: request.ctx, paramCount: parameters.count
                          ),
                          zip(callback.params, annotations).allSatisfy({ expected, annotation in
                              annotation.map {
                                  !typeContainsErrorType($0, sema: sema) && sema.types.isSubtype(expected, $0)
                              } ?? true
                          })
                    else { return false }
                }
                // The ordinary invocation will infer the actual callback body.
                argumentTypes.append(sema.types.anyType)
            case .callableRef:
                argumentTypes.append(sema.types.anyType)
            case let .nameRef(name, _) where locals[name]?.isInitialized == true
                && locals[name]?.isMutable == false:
                guard let value = locals[name],
                      !locals.delegatedLocalSymbols.contains(value.symbol),
                      !typeContainsErrorType(value.type, sema: sema)
                else { return false }
                argumentTypes.append(value.type)
            default:
                guard let type = sema.bindings.exprType(for: argument.expr),
                      !typeContainsErrorType(type, sema: sema)
                else { return false }
                argumentTypes.append(type)
            }
        }
        return callableValueAcceptsArgumentShape(
            function, site: .boundValue, request: request,
            argTypes: argumentTypes, locals: locals
        ) && !localExtensionFunctionShadowsCallableValue(
            local, request: request, argumentTypes: argumentTypes,
            receiverType: request.safeCall ? sema.types.makeNonNullable(receiverType) : receiverType
        )
    }

    func inferLexicalExtensionCallableInvocation(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        argumentTypes: [TypeID],
        locals: inout LocalBindings
    ) -> TypeID? {
        guard !request.ctx.ast.arena.isInfixCall(request.id) else { return nil }
        let sema = request.ctx.sema
        let name = request.calleeName
        let callSiteReceiver = request.safeCall
            ? sema.types.makeNonNullable(receiverType)
            : receiverType
        let candidateType: TypeID?
        if let local = locals[name] {
            // A local `fun T.name()` is a declaration, not a function value:
            // naming it bare is rejected (KUU-3007), so leave it to the
            // ordinary candidate path that ranks it above package extensions.
            guard sema.symbols.symbol(local.symbol)?.kind != .function else { return nil }
            if localExtensionFunctionShadowsCallableValue(
                local, request: request,
                argumentTypes: argumentTypes, receiverType: callSiteReceiver
            ) {
                return nil
            }
            candidateType = local.type
        } else if let implicitReceiver = request.ctx.implicitReceiverType,
                  sema.types.nullability(of: implicitReceiver) != .nullable,
                  let property = driver.helpers.lookupMemberProperty(
                      named: name,
                      receiverType: sema.types.makeNonNullable(implicitReceiver),
                      sema: sema
                  ),
                  let propertySymbol = sema.symbols.symbol(property.symbol),
                  request.ctx.visibilityChecker.isAccessible(
                      propertySymbol,
                      fromFile: request.ctx.currentFileID,
                      enclosingClass: request.ctx.enclosingClassSymbol
                  ) {
            if nearerTierExtensionFunctionShadowsCallableValue(
                implicitReceivers: [sema.types.makeNonNullable(implicitReceiver)],
                maximumScopePriority: 0,
                request: request,
                argumentTypes: argumentTypes,
                receiverType: callSiteReceiver
            ) {
                return nil
            }
            candidateType = property.type
        } else {
            let property = request.ctx.cachedScopeLookup(name).first(where: {
                sema.symbols.symbol($0)?.kind == .property
                    && sema.symbols.extensionPropertyReceiverType(for: $0) == nil
            })
            if property != nil,
               nearerTierExtensionFunctionShadowsCallableValue(
                   implicitReceivers: request.ctx.implicitReceiverMemberLookupEntries().map(\.type),
                   maximumScopePriority: 3,
                   request: request,
                   argumentTypes: argumentTypes,
                   receiverType: callSiteReceiver
               ) {
                return nil
            }
            candidateType = property.flatMap { sema.symbols.propertyType(for: $0) }
        }
        guard let candidateType,
              case let .functionType(candidateFunction) = sema.types.kind(of: candidateType),
              let declaredReceiver = candidateFunction.receiver,
              sema.types.isSubtype(request.safeCall ? sema.types.makeNonNullable(receiverType) : receiverType, declaredReceiver),
              candidateFunction.params.count == request.args.count,
              !request.args.contains(where: { $0.label != nil || $0.isSpread })
        else {
            return nil
        }
        for (index, argument) in request.args.enumerated() {
            let parameter = candidateFunction.params[index]
            if case let .lambdaLiteral(parameters, _, _, _) = request.ctx.ast.arena.expr(argument.expr) {
                if case let .functionType(function) = sema.types.kind(of: sema.types.makeNonNullable(parameter)) {
                    if parameters.isEmpty ? function.params.count > 1 : function.params.count != parameters.count {
                        return nil
                    }
                } else if !parameters.isEmpty {
                    return nil
                }
            }
            if integerLiteralFitsParameter(argument.expr, parameterType: parameter, ctx: request.ctx) { continue }
            if let argumentType = sema.bindings.exprType(for: argument.expr),
               request.ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef != true,
               !sema.types.isSubtype(argumentType, parameter),
               sema.types.functionArgumentConversionType(from: argumentType, to: parameter) == nil
            {
                return nil
            }
        }

        // A losing earlier candidate attempt may have inferred these
        // arguments against the wrong parameter list and left error
        // diagnostics inside their ranges. They are re-inferred below under
        // the receiver-function's own parameters, so stale argument errors
        // must not leak past a successful bind (KUU-3145).
        var removedArgumentDiagnostics: [(ExprID, Diagnostic)] = []
        for argument in request.args {
            guard let argumentRange = request.ctx.ast.arena.exprRange(argument.expr) else { continue }
            for removed in sema.diagnostics.removeErrorDiagnostics(containedIn: argumentRange) {
                removedArgumentDiagnostics.append((argument.expr, removed))
            }
        }
        defer {
            for (argumentExpr, diagnostic) in removedArgumentDiagnostics
            where sema.bindings.exprType(for: argumentExpr) == sema.types.errorType {
                sema.diagnostics.emit(diagnostic)
            }
        }

        let calleeExpr = request.ctx.ast.arena.appendExpr(.nameRef(name, request.range))
        let calleeType: TypeID
        if let local = locals[name],
           sema.symbols.symbol(local.symbol)?.kind == .function
        {
            // A local function's `locals` entry is a value binding for the
            // declared symbol, but name-ref inference rejects function
            // symbols in value position. For a local extension function,
            // re-inferring the synthesized callee also rejects its bare name
            // (KUU-3007). This is an invocation callee, not a user-written
            // function value, so bind the resolved symbol and its
            // receiver-carrying function type directly.
            sema.bindings.bindIdentifier(calleeExpr, symbol: local.symbol)
            sema.bindings.bindExprType(calleeExpr, type: local.type)
            calleeType = local.type
        } else {
            calleeType = driver.inferExpr(calleeExpr, ctx: request.ctx, locals: &locals)
        }
        guard case let .functionType(functionType) = sema.types.kind(of: calleeType),
              functionType.receiver != nil
        else {
            return driver.helpers.bindAndReturnErrorType(request.id, sema: sema)
        }
        guard functionType.nullability == .nonNull, request.explicitTypeArgs.isEmpty else {
            request.ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0024",
                "Cannot invoke nullable or type-argument-qualified function value '\(request.ctx.interner.resolve(name))'.",
                range: request.range
            )
            return driver.helpers.bindAndReturnErrorType(request.id, sema: sema)
        }
        let argumentTypes = request.args.enumerated().map { index, argument in
            driver.inferExpr(
                argument.expr,
                ctx: request.ctx,
                locals: &locals,
                expectedType: functionType.params.indices.contains(index) ? functionType.params[index] : nil
            )
        }
        let result = inferCallableValueInvocation(
            request.id,
            calleeType: calleeType,
            callableTarget: driver.helpers.callableTargetForCalleeExpr(calleeExpr, sema: sema),
            args: [CallArgument(expr: request.receiverID)] + request.args,
            argTypes: [request.safeCall ? sema.types.makeNonNullable(receiverType) : receiverType] + argumentTypes,
            range: request.range,
            ctx: request.ctx,
            locals: &locals,
            expectedType: request.expectedType,
            arityPolicy: .receiverRequiredExplicit,
            extensionCallableExpr: calleeExpr
        ) ?? sema.types.errorType
        if let symbol = sema.bindings.identifierSymbol(for: calleeExpr) {
            sema.bindings.bindIdentifier(request.id, symbol: symbol)
        }
        let finalType = request.safeCall ? sema.types.makeNullable(result) : result
        sema.bindings.bindExprType(request.id, type: finalType)
        return finalType
    }

    private func applicableShadowingExtensionFunction(
        _ candidate: SymbolID,
        request: MemberCallInferenceRequest,
        argumentTypes: [TypeID],
        receiverType: TypeID
    ) -> Bool {
        let ctx = request.ctx
        let sema = ctx.sema
        guard let symbol = sema.symbols.symbol(candidate),
              symbol.kind == .function,
              let declaredReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
              extensionReceiverMatchesDuringBuilderInference(
                  callSiteReceiver: receiverType,
                  declaredReceiver: declaredReceiver,
                  ctx: ctx
              )
        else { return false }
        return extensionCandidateMatchesCallShape(
            candidate, request: request, argumentTypes: argumentTypes, receiverType: receiverType
        )
    }

    private func localExtensionFunctionShadowsCallableValue(
        _ value: LocalBindings.Value,
        request: MemberCallInferenceRequest,
        argumentTypes: [TypeID],
        receiverType: TypeID
    ) -> Bool {
        let ctx = request.ctx
        let sema = ctx.sema
        let name = request.calleeName
        var functionSymbol: SymbolID?
        var functionDepth = 0
        var valueDepth: Int?
        var scope = ctx.scope as? BaseScope
        var depth = 0
        while let base = scope {
            let candidates = base.candidates(for: name)
            if functionSymbol == nil,
               let match = candidates.first(where: { candidate in
                   sema.symbols.symbol(candidate)?.flags.contains(.localFunction) == true
                       && applicableShadowingExtensionFunction(
                           candidate, request: request, argumentTypes: argumentTypes,
                           receiverType: receiverType
                       )
               }) {
                functionSymbol = match
                functionDepth = depth
            }
            if valueDepth == nil,
               candidates.contains(value.symbol)
                   || base.declaresLocalValueOrClassifier(named: name) {
                valueDepth = depth
            }
            if functionSymbol != nil, valueDepth != nil { break }
            scope = base.parent as? BaseScope
            depth += 1
        }
        guard let functionSymbol else { return false }
        if let valueDepth {
            return functionDepth <= valueDepth
        }
        guard let owner = sema.symbols.valueParameterOwner(for: value.symbol),
              let ownerRange = sema.symbols.symbol(owner)?.declSite,
              let functionRange = sema.symbols.symbol(functionSymbol)?.declSite
        else { return false }
        return ownerRange.contains(functionRange)
    }

    private func nearerTierExtensionFunctionShadowsCallableValue(
        implicitReceivers: [TypeID],
        maximumScopePriority: Int,
        request: MemberCallInferenceRequest,
        argumentTypes: [TypeID],
        receiverType: TypeID
    ) -> Bool {
        let ctx = request.ctx
        let sema = ctx.sema
        let name = request.calleeName
        if ctx.scope.lookupMergingChain(name).contains(where: { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.flags.contains(.localFunction)
                      || callableInvocationScopePriority(candidate, named: name, ctx: ctx) <= maximumScopePriority
            else { return false }
            return applicableShadowingExtensionFunction(
                candidate, request: request, argumentTypes: argumentTypes,
                receiverType: receiverType
            )
        }) {
            return true
        }
        return implicitReceivers.contains { receiver in
            driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: receiver, sema: sema, interner: ctx.interner
            ).contains(where: {
                applicableShadowingExtensionFunction(
                    $0, request: request, argumentTypes: argumentTypes,
                    receiverType: receiverType
                )
            })
        }
    }
}
