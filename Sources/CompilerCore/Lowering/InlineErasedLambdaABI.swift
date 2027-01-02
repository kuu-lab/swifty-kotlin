import RuntimeABI

enum InlineErasedLambdaABI {
    static let erasedFunctionInvokeCallees = Set(RuntimeFunctionInvocation.byName.keys)

    static func unboxErasedArithmeticArgumentsIfNeeded(
        callee: InternedString,
        arguments: [KIRExprID],
        module: KIRModule,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> [KIRExprID] {
        let primitive: PrimitiveType? = switch ctx.interner.resolve(callee) {
        case "kk_op_fadd", "kk_op_fsub", "kk_op_fmul", "kk_op_fdiv": .float
        case "kk_op_dadd", "kk_op_dsub", "kk_op_dmul", "kk_op_ddiv": .double
        default: nil
        }
        guard let primitive, let types = ctx.sema?.types else {
            return arguments
        }
        var normalized = arguments
        for index in arguments.indices {
            let argument = arguments[index]
            // Keep the original scan-first order for explicit parallel transforms.
            let erasedByType: Bool? = module.arena.isParallelTransformActive
                ? nil : isErasedType(module.arena.exprType(argument), ctx: ctx)
            let isErasedInvokeResult = erasedByType != true && body.reversed().contains { instruction in
                guard case let .call(_, invokeCallee, _, callResult, _, _, _, _) = instruction else {
                    return false
                }
                return callResult == argument
                    && Self.erasedFunctionInvokeCallees.contains(ctx.interner.resolve(invokeCallee))
            }
            guard (erasedByType ?? isErasedType(module.arena.exprType(argument), ctx: ctx))
                || isErasedInvokeResult else { continue }
            let targetType = types.make(.primitive(primitive, .nonNull))
            let unboxed = module.arena.appendTemporary(type: targetType)
            emitNonThrowingCall(
                callee: ctx.boxingCallees(in: module.arena).requiredUnboxCallee(for: primitive),
                arg: argument,
                result: unboxed, into: &body
            )
            normalized[index] = unboxed
        }
        return normalized
    }

    static func boxSubstitutedErasedArguments(
        originalArguments: [KIRExprID],
        loweredArguments: [KIRExprID],
        module: KIRModule,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> [KIRExprID] {
        guard originalArguments.count == loweredArguments.count, let types = ctx.sema?.types else {
            return loweredArguments
        }
        var boxed = loweredArguments
        // Reverse lookup from every primitive unbox callee to its primitive,
        // used when the argument has no expression type (imported bodies omit
        // them) but its producer is a `kk_unbox_*` call — still a raw primitive.
        // `.int` is listed last so it wins the shared `__kk_unbox_int_static`
        // entry over byte/short/uint-sized primitives: re-boxing a widened int
        // payload as an Int box preserves the bits the callee will unbox.
        var primitiveByUnboxCallee: [InternedString: PrimitiveType]?
        for index in loweredArguments.indices.dropFirst() {
            // A concrete primitive arg gets a plain box here; enum/value-class
            // args stay raw so a later nominal-aware boundary keeps their tag.
            // The invoke slot is erased `Any`, so this holds even when the
            // imported body's own type is concrete: a body-local primitive
            // (e.g. the loop counter `init(index)` in `AtomicIntArray(size,
            // init)`) serializes unboxed, yet the value substituted for the
            // callback may declare a broader parameter — `(Any) -> Int` via
            // parameter contravariance — and would then see a bare integer
            // (KUU-4599).
            let primitive: PrimitiveType?
            if let loweredType = module.arena.exprType(loweredArguments[index]),
               case let .primitive(kind, .nonNull) = types.kind(of: loweredType) {
                primitive = kind
            } else {
                if primitiveByUnboxCallee == nil {
                    var table: [InternedString: PrimitiveType] = [:]
                    let unboxTable = ctx.boxingCallees(in: module.arena)
                    let allPrimitives: [PrimitiveType] = [
                        .byte, .short, .uint, .ubyte, .ushort,
                        .long, .ulong, .boolean, .float, .double, .char, .int,
                    ]
                    for kind in allPrimitives {
                        if let callee = unboxTable.unboxCallee(for: kind) {
                            table[callee] = kind
                        }
                        let nonNull = types.make(.primitive(kind, .nonNull))
                        if let callee = unboxTable.unboxCallee(
                            for: nonNull, types: types,
                            requireNonNull: true, preferStaticPrimitive: true
                        ) {
                            table[callee] = kind
                        }
                    }
                    primitiveByUnboxCallee = table
                }
                var value = loweredArguments[index]
                var visited: Set<KIRExprID> = []
                var resolved: PrimitiveType?
                producerSearch: while visited.insert(value).inserted {
                    let definition = body.reversed().first { instruction in
                        switch instruction {
                        case let .copy(_, to):
                            return to == value
                        case let .call(_, _, _, result, _, _, _, _):
                            return result == value
                        default:
                            return false
                        }
                    }
                    guard let definition else { break }
                    switch definition {
                    case let .copy(from, _):
                        value = from
                    case let .call(_, callee, _, _, _, _, _, _):
                        resolved = primitiveByUnboxCallee?[callee]
                        break producerSearch
                    default:
                        break producerSearch
                    }
                }
                primitive = resolved
            }
            guard let primitive else {
                continue
            }
            let boxedArg = module.arena.appendTemporary(type: types.anyType)
            emitNonThrowingCall(
                callee: ctx.boxingCallees(in: module.arena).requiredBoxCallee(for: primitive),
                arg: loweredArguments[index],
                result: boxedArg, into: &body
            )
            boxed[index] = boxedArg
        }
        return boxed
    }

    static func substitutedErasedResultUnboxingCallee(
        originalResult: KIRExprID,
        loweredResult: KIRExprID,
        expectedType: TypeID?,
        module: KIRModule,
        ctx: KIRContext
    ) -> InternedString? {
        guard isErasedType(module.arena.exprType(originalResult), ctx: ctx) || expectedType != nil,
              let primitive = nonNullPrimitiveKind(
                  of: expectedType ?? module.arena.exprType(loweredResult),
                  ctx: ctx
              )
        else {
            return nil
        }
        return ctx.boxingCallees(in: module.arena).requiredUnboxCallee(for: primitive)
    }

    static func importedLambdaInvokeReturnType(
        inlineTarget: KIRFunction,
        invokedParameter: SymbolID?,
        typeSubstitution: InlineTypeSubstitution?,
        ctx: KIRContext
    ) -> TypeID? {
        guard let types = ctx.sema?.types else { return nil }
        let candidates: [(symbol: UInt64, returnType: TypeID)] = inlineTarget.params.compactMap { parameter in
            guard case let .functionType(functionType) = types.kind(of: parameter.type) else {
                return nil
            }
            return (UInt64(UInt32(bitPattern: parameter.symbol.rawValue)), functionType.returnType)
        }
        let selection = requireLeanResult(LeanParser.runScan(InlineLambdaReturnSelectionInput(
            symbols: candidates.map(\.symbol),
            hasInvokedSymbol: invokedParameter != nil,
            invokedSymbol: invokedParameter.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? 0
        )))
        guard selection.indexPlusOne != 0 else { return nil }
        precondition(selection.indexPlusOne <= UInt64(candidates.count))
        let returnType = candidates[Int(selection.indexPlusOne - 1)].returnType
        return typeSubstitution?.applying(to: returnType, in: ctx) ?? returnType
    }

    static func usesErasedLambdaABI(_ inlineTarget: KIRFunction, ctx: KIRContext) -> Bool {
        guard ctx.sema?.symbols.symbol(inlineTarget.symbol)?.flags.contains(.importedLibrary) == true,
              let types = ctx.sema?.types
        else {
            return false
        }
        return inlineTarget.params.contains { param in
            if case .functionType = types.kind(of: param.type) { return true }
            return false
        }
    }

    private static func isErasedType(_ type: TypeID?, ctx: KIRContext) -> Bool {
        guard let type, let types = ctx.sema?.types else { return false }
        switch types.kind(of: type) {
        case .typeParam, .any:
            return true
        default:
            return false
        }
    }

    private static func resolvedPrimitive(
        of type: TypeID?,
        ctx: KIRContext
    ) -> (kind: PrimitiveType, nullability: Nullability)? {
        guard let type, let types = ctx.sema?.types,
              let symbols = ctx.sema?.symbols
        else {
            return nil
        }
        let resolvedKind = resolveValueClassKind(
            types.kind(of: type),
            types: types,
            symbols: symbols
        )
        guard case let .primitive(primitive, nullability) = resolvedKind else { return nil }
        return (primitive, nullability)
    }

    static func nonNullPrimitiveKind(of type: TypeID?, ctx: KIRContext) -> PrimitiveType? {
        guard let resolved = resolvedPrimitive(of: type, ctx: ctx),
              resolved.nullability == .nonNull
        else { return nil }
        return resolved.kind
    }

    /// A nullable primitive kind whose raw representation can collide with the
    /// null sentinel (Long.MIN_VALUE, ULong 2^63, Double -0.0). A lambda
    /// parameter of one of these types must keep the box-or-sentinel
    /// representation it receives across the erased boundary: unboxing a boxed
    /// colliding element would produce the same bits as null (KUU-3661).
    private static func nullableSentinelCollidingPrimitive(
        of type: TypeID?,
        ctx: KIRContext
    ) -> PrimitiveType? {
        guard let resolved = resolvedPrimitive(of: type, ctx: ctx),
              resolved.nullability == .nullable,
              resolved.kind == .long || resolved.kind == .ulong || resolved.kind == .double
        else { return nil }
        return resolved.kind
    }

    private static func primitiveKind(of type: TypeID?, ctx: KIRContext) -> PrimitiveType? {
        resolvedPrimitive(of: type, ctx: ctx)?.kind
    }

    static func unboxErasedLambdaArguments(
        arguments: [KIRExprID],
        lambdaFunction: KIRFunction,
        module: KIRModule,
        ctx: KIRContext,
        erasedCallConvention: Bool = false,
        into body: inout KIRLoweringEmitContext
    ) -> [KIRExprID] {
        guard arguments.count == lambdaFunction.params.count else {
            return arguments
        }
        var normalized = arguments
        for index in arguments.indices {
            let parameterType = lambdaFunction.params[index].type
            let argumentType = module.arena.exprType(arguments[index])
            let argumentIsErased = argumentType
                .map { isErasedType($0, ctx: ctx) } ?? erasedCallConvention

            if !argumentIsErased,
               let argumentType,
               let types = ctx.sema?.types,
               case let .primitive(sourcePrimitive, .nullable) = types.kind(of: argumentType),
               case let .primitive(targetPrimitive, .nonNull) = types.kind(of: parameterType),
               sourcePrimitive == targetPrimitive
            {
                let unboxed = module.arena.appendTemporary(type: parameterType)
                body.append(.copy(from: arguments[index], to: unboxed))
                normalized[index] = unboxed
                continue
            }

            if argumentType == nil, erasedCallConvention,
               primitiveKind(of: parameterType, ctx: ctx) == nil
            {
                let typedArgument = module.arena.appendTemporary(type: parameterType)
                body.append(.copy(from: arguments[index], to: typedArgument))
                normalized[index] = typedArgument
                continue
            }

            // A Long?/ULong?/Double? parameter keeps the box-or-sentinel
            // representation: unboxing a boxed Long.MIN_VALUE / 2^63 / -0.0
            // element here would produce the same bits as the null sentinel,
            // so a real value would later read as null (KUU-3661). The
            // boxing callee passes boxes and the sentinel through verbatim —
            // and boxes any raw bits that arrived unwrapped — which is
            // exactly the normalization a nullable primitive slot needs.
            if argumentIsErased,
               let sentinelColliding = nullableSentinelCollidingPrimitive(
                   of: parameterType, ctx: ctx
               )
            {
                let bound = module.arena.appendTemporary(type: parameterType)
                emitNonThrowingCall(
                    callee: ctx.boxingCallees(in: module.arena).requiredBoxCallee(for: sentinelColliding),
                    arg: arguments[index],
                    result: bound, into: &body
                )
                normalized[index] = bound
                continue
            }

            guard argumentIsErased,
                  let primitive = primitiveKind(of: parameterType, ctx: ctx)
            else {
                continue
            }
            if isAlreadyUnboxedPrimitiveArgument(
                arguments[index],
                primitive: primitive,
                module: module,
                ctx: ctx,
                body: body
            ) {
                if argumentType == nil {
                    let typedArgument = module.arena.appendTemporary(type: parameterType)
                    body.append(.copy(from: arguments[index], to: typedArgument))
                    normalized[index] = typedArgument
                }
                continue
            }
            let unboxed = module.arena.appendTemporary(type: parameterType)
            emitNonThrowingCall(
                callee: ctx.boxingCallees(in: module.arena).requiredUnboxCallee(for: primitive),
                arg: arguments[index],
                result: unboxed, into: &body
            )
            normalized[index] = unboxed
        }
        return normalized
    }

    private static func isAlreadyUnboxedPrimitiveArgument(
        _ argument: KIRExprID,
        primitive: PrimitiveType,
        module: KIRModule,
        ctx: KIRContext,
        body: KIRLoweringEmitContext
    ) -> Bool {
        let unboxTable = ctx.boxingCallees(in: module.arena)
        var primitiveUnboxCallees: Set<InternedString> = []
        if let callee = unboxTable.unboxCallee(for: primitive) {
            primitiveUnboxCallees.insert(callee)
        }
        if let types = ctx.sema?.types {
            if primitive == .double {
                // Keep recognizing this export in previously generated inline KIR.
                primitiveUnboxCallees.insert(ctx.interner.intern("kk_unbox_double_nonnull"))
            }
            let nonNullType = types.make(.primitive(primitive, .nonNull))
            if let callee = unboxTable.unboxCallee(
                for: nonNullType,
                types: types,
                requireNonNull: true,
                preferStaticPrimitive: true
            ) {
                primitiveUnboxCallees.insert(callee)
            }
        }
        guard let alreadyUnboxed = LeanParser.inlineArgumentAlreadyUnboxed(
            argument, in: body.instructions, unboxCallees: primitiveUnboxCallees
        ) else {
            preconditionFailure("Lean inline argument unboxing decision is unavailable or malformed")
        }
        return alreadyUnboxed
    }

    static func boxErasedLambdaResultIfNeeded(
        returnedExpr: KIRExprID,
        result: KIRExprID,
        module: KIRModule,
        ctx: KIRContext,
        erasedCallConvention: Bool = false,
        into body: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let resultType = module.arena.exprType(result)
        let resultIsErased = resultType.map { isErasedType($0, ctx: ctx) } ?? erasedCallConvention
        guard resultIsErased,
              let sema = ctx.sema,
              let returnedType = module.arena.exprType(returnedExpr)
        else {
            return returnedExpr
        }
        let returnedKind = resolveValueClassKind(
            sema.types.kind(of: returnedType), types: sema.types, symbols: sema.symbols
        )
        let requireNonNull: Bool = if case .primitive = returnedKind { false } else { true }
        return boxValueForAnySlot(
            returnedExpr,
            sourceType: returnedType,
            types: sema.types,
            symbols: sema.symbols,
            interner: ctx.interner,
            arena: module.arena,
            resultType: resultType ?? sema.types.anyType,
            requireNonNull: requireNonNull,
            sema: sema,
            cache: ctx.nominalDispatchCache,
            into: &body.instructions
        )
    }

    /// Binds a String argument to an erased (type-parameter or `Any`)
    /// parameter of a spliced body by boxing its flat aggregate into the raw
    /// handle the body's erased slots carry. Substituting the aggregate
    /// directly smears its four fields across the argument registers of
    /// erased consumers such as `kk_function_invoke` adapters and
    /// `kk_any_to_string` (KUU-3195) — the same hazard KUU-3234 fixed for
    /// imported bodies in `boxPrimitiveArgumentsForErasedParameters`, which
    /// already boxes `.stringStruct` arguments through this same
    /// `kk_string_from_flat` bridge before the expansion runs.
    static func bindStringArgumentToErasedParameter(
        _ argument: KIRExprID,
        parameterType: TypeID,
        module: KIRModule,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        guard isErasedType(parameterType, ctx: ctx),
              let types = ctx.sema?.types,
              let argumentType = module.arena.exprType(argument),
              case let .stringStruct(nullability) = types.kind(of: argumentType)
        else {
            return argument
        }
        if nullability != .nonNull {
            let boxed = module.arena.appendTemporary(type: types.nullableAnyType)
            body.append(.copy(from: argument, to: boxed))
            return boxed
        }
        let boxed = module.arena.appendTemporary(type: types.anyType)
        emitNonThrowingCall(
            callee: ctx.interner.intern("kk_string_from_flat"),
            arg: argument,
            result: boxed, into: &body
        )
        return boxed
    }

    static func bindArgumentToReferenceParameter(
        _ argument: KIRExprID,
        parameterType: TypeID,
        module: KIRModule,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        guard let sema = ctx.sema,
              let argumentType = module.arena.exprType(argument),
              ABILoweringPass().boxingPlan(
                  argType: argumentType,
                  paramType: parameterType,
                  callee: nil,
                  types: sema.types,
                  interner: ctx.interner,
                  boxingCalleeTable: ctx.boxingCallees(in: module.arena),
                  symbols: sema.symbols,
                  boxTypeParamBoundary: true
              ) != nil
        else {
            return argument
        }
        let slotType = if case .typeParam = sema.types.kind(of: parameterType) {
            sema.types.nullableAnyType
        } else {
            parameterType
        }
        let bound = module.arena.appendTemporary(type: slotType)
        body.append(.copy(from: argument, to: bound))
        return bound
    }

    /// Binds a non-null enum argument to an interface-typed parameter of a
    /// spliced body through a parameter-typed `copy`, so ABILoweringPass boxes
    /// it (`kk_enum_box_ordinal` + itable registration) the way it boxes the
    /// argument of the equivalent non-inline call. Substituting the raw ordinal
    /// directly would leave an interface member call in the body dispatching
    /// on a bare Int, since nothing downstream sees the enum-to-interface edge.
    static func bindEnumArgumentToInterfaceParameter(
        _ argument: KIRExprID,
        parameterType: TypeID,
        module: KIRModule,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        guard let sema = ctx.sema,
              let argumentType = module.arena.exprType(argument),
              case let .classType(argumentClass) = sema.types.kind(of: argumentType),
              argumentClass.nullability == .nonNull,
              let argumentInfo = sema.symbols.symbol(argumentClass.classSymbol),
              argumentInfo.kind == .enumClass,
              !argumentInfo.flags.contains(.synthetic),
              case let .classType(parameterClass) = sema.types.kind(of: parameterType),
              sema.symbols.symbol(parameterClass.classSymbol)?.kind == .interface
        else {
            return argument
        }
        let bound = module.arena.appendTemporary(type: parameterType)
        body.append(.copy(from: argument, to: bound))
        return bound
    }

    static func boxPrimitiveArgumentsForErasedParameters(
        arguments: [KIRExprID],
        inlineTarget: KIRFunction,
        module: KIRModule,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> [KIRExprID] {
        guard arguments.count == inlineTarget.params.count, let types = ctx.sema?.types else {
            return arguments
        }
        var boxed = arguments
        for index in arguments.indices {
            // Only true primitives need the explicit box: enum and value-class
            // arguments keep their nominal expr type, so the erased slots they
            // reach downstream (e.g. the `__kk_sequence_generate` seed bridge)
            // still see the concrete class and emit `kk_enum_box_ordinal` /
            // `kk_tag_value_class_box` instead of a tagless primitive box.
            guard isErasedType(inlineTarget.params[index].type, ctx: ctx),
                  let argType = module.arena.exprType(arguments[index])
            else {
                continue
            }
            switch types.kind(of: argType) {
            case let .primitive(primitive, .nonNull):
                let boxedResult = module.arena.appendTemporary(type: types.anyType)
                emitNonThrowingCall(
                    callee: ctx.boxingCallees(in: module.arena).requiredBoxCallee(for: primitive),
                    arg: arguments[index],
                    result: boxedResult, into: &body
                )
                boxed[index] = boxedResult
            case let .stringStruct(nullability):
                // String arguments arrive as flat aggregates, but an erased
                // parameter slot must carry the boxed handle the imported body
                // unwraps (`kk_string_to_flat` inside e.g. `"x".let { ... }`).
                // Substituting the aggregate directly smears its fields across
                // the call's argument registers (KUU-3234). Nullable arguments
                // also need the null-aware aggregate-to-handle bridge.
                if nullability != .nonNull {
                    let boxedResult = module.arena.appendTemporary(type: types.nullableAnyType)
                    body.append(.copy(from: arguments[index], to: boxedResult))
                    boxed[index] = boxedResult
                    continue
                }
                let boxedResult = module.arena.appendTemporary(type: types.anyType)
                emitNonThrowingCall(
                    callee: ctx.interner.intern("kk_string_from_flat"),
                    arg: arguments[index],
                    result: boxedResult, into: &body
                )
                boxed[index] = boxedResult
            default:
                continue
            }
        }
        return boxed
    }

    static func unboxErasedInlineResultIfNeeded(
        returnedExpr: KIRExprID,
        result: KIRExprID,
        inlineTarget: KIRFunction,
        module: KIRModule,
        ctx: KIRContext,
        into body: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        guard isErasedType(inlineTarget.returnType, ctx: ctx),
              let resultType = module.arena.exprType(result),
              let sema = ctx.sema
        else {
            return returnedExpr
        }

        let returnedType = module.arena.exprType(returnedExpr)
        let resultKind = resolveValueClassKind(
            sema.types.kind(of: resultType),
            types: sema.types,
            symbols: sema.symbols
        )
        if case .stringStruct(.nonNull) = resultKind,
           isErasedType(returnedType, ctx: ctx)
        {
            let unboxed = module.arena.appendTemporary(type: resultType)
            emitNonThrowingCall(
                callee: ctx.interner.intern("kk_string_to_flat"),
                arg: returnedExpr,
                result: unboxed, into: &body
            )
            return unboxed
        }

        guard let primitive = nonNullPrimitiveKind(of: resultType, ctx: ctx),
              nonNullPrimitiveKind(of: returnedType, ctx: ctx) == nil
        else {
            return returnedExpr
        }
        let unboxed = module.arena.appendTemporary(type: resultType)
        emitNonThrowingCall(
            callee: ctx.boxingCallees(in: module.arena).requiredUnboxCallee(for: primitive),
            arg: returnedExpr,
            result: unboxed, into: &body
        )
        return unboxed
    }
}
