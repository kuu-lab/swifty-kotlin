
final class ConsolePrintLoweringPass: LoweringPass {
    static let name = "ConsolePrintLowering"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    private static let rewriteBinding = ConsolePrintRewriteScalar(resolve: LeanParser.resolveFeatureSymbol)

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        _ = module
        _ = ctx
        return true
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let sema = ctx.sema else {
            module.recordLowering(Self.name)
            return
        }
        guard let rewriteBinding = Self.rewriteBinding else {
            throw CompilerPipelineError.invalidInput("Lean console print rewrite planner is unavailable.")
        }
        let rawPrintCallee = ctx.interner.intern("__kk_print_raw")
        let intType = sema.types.intType
        let stringType = sema.types.stringType
        let kotlinName = ctx.interner.intern("kotlin")
        let ioName = ctx.interner.intern("io")
        let printlnName = ctx.interner.intern("println")
        let printName = ctx.interner.intern("print")

        module.arena.transformFunctions { function in
            var updated = function
            var newBody = KIRLoweringEmitContext()
            newBody.instructions.reserveCapacity(function.body.count)
            var nextLabel = Self.maxLabelNumber(in: function.body) + 1
            func allocateLabel() -> Int32 {
                defer { nextLabel += 1 }
                return nextLabel
            }

            for (index, instruction) in function.body.enumerated() {
                newBody.currentSourceRange = index < function.instructionLocations.count
                    ? function.instructionLocations[index]
                    : nil
                switch instruction {
                case let .call(symbol, callee, arguments, result, _, _, _, _):
                    if let rewrite = Self.consolePrintRewrite(
                        binding: rewriteBinding,
                        symbol: symbol,
                        callee: callee,
                        arguments: arguments,
                        sema: sema,
                        kotlinName: kotlinName,
                        ioName: ioName,
                        printlnName: printlnName,
                        printName: printName
                    ),
                       self.rewritePrintCall(
                           isPrintln: rewrite.isPrintln,
                           argument: rewrite.argument,
                           result: result,
                           arena: module.arena,
                           sema: sema,
                           interner: ctx.interner,
                           rawPrintCallee: rawPrintCallee,
                           stringType: stringType,
                           intType: intType,
                           newBody: &newBody,
                           allocateLabel: allocateLabel
                       )
                    {
                        continue
                    }
                    newBody.append(instruction)
                default:
                    newBody.append(instruction)
                }
            }
            updated.replaceBody(newBody)
            return updated
        }
        module.recordLowering(Self.name)
    }

    private enum PrintRewrite: UInt8 {
        case keep = 0
        case printEmpty = 1
        case printlnEmpty = 2
        case printValue = 3
        case printlnValue = 4
    }

    private static func consolePrintRewrite(
        binding: ConsolePrintRewriteScalar,
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        sema: SemaModule,
        kotlinName: InternedString,
        ioName: InternedString,
        printlnName: InternedString,
        printName: InternedString
    ) -> (argument: KIRExprID?, isPrintln: Bool)? {
        let resolvedID = symbol.flatMap { $0 == .invalid ? nil : $0 }
        let resolvedSymbol = resolvedID.flatMap(sema.symbols.symbol)
        let qualifiedName = resolvedSymbol?.fqName ?? []
        let input = ConsolePrintRewriteInput(
            argumentCount: UInt64(arguments.count),
            hasResolvedSymbol: resolvedID == nil ? 0 : 1,
            qualifiedNameCount: UInt64(qualifiedName.count),
            hasKotlinPrefix: qualifiedName.first == kotlinName ? 1 : 0,
            hasIoPrefix: qualifiedName.dropFirst().first == ioName ? 1 : 0,
            resolvedName: UInt32(bitPattern: (resolvedSymbol?.name ?? .invalid).rawValue),
            callee: UInt32(bitPattern: callee.rawValue),
            printName: UInt32(bitPattern: printName.rawValue),
            printlnName: UInt32(bitPattern: printlnName.rawValue)
        )
        guard let result = binding.call(input), let rewrite = PrintRewrite(rawValue: result.action) else {
            preconditionFailure("Invalid Lean console print rewrite plan")
        }
        return switch rewrite {
        case .keep: nil
        case .printEmpty: (nil, false)
        case .printlnEmpty: (nil, true)
        case .printValue: (arguments[0], false)
        case .printlnValue: (arguments[0], true)
        }
    }

    private func rewritePrintCall(
        isPrintln: Bool,
        argument: KIRExprID?,
        result: KIRExprID?,
        arena: KIRArena,
        sema: SemaModule,
        interner: StringInterner,
        rawPrintCallee: InternedString,
        stringType: TypeID,
        intType: TypeID,
        newBody: inout KIRLoweringEmitContext,
        allocateLabel: () -> Int32
    ) -> Bool {
        guard let argument else {
            if isPrintln {
                let newline = appendStringLiteralConst("\n", arena: arena, interner: interner, stringType: stringType, to: &newBody)
                appendPrintRaw(newline, rawPrintCallee: rawPrintCallee, to: &newBody)
            }
            appendUnitResult(result, to: &newBody)
            return true
        }

        if let stringExpr = primitiveToStringExpression(
            argument: argument,
            arena: arena,
            sema: sema,
            interner: interner,
            stringType: stringType,
            intType: intType,
            newBody: &newBody
        ) {
            appendPrintRaw(stringExpr, rawPrintCallee: rawPrintCallee, to: &newBody)
            if isPrintln {
                let newline = appendStringLiteralConst("\n", arena: arena, interner: interner, stringType: stringType, to: &newBody)
                appendPrintRaw(newline, rawPrintCallee: rawPrintCallee, to: &newBody)
            }
            appendUnitResult(result, to: &newBody)
            return true
        }

        let argType = arena.exprType(argument) ?? sema.types.anyType
        let nonNullType = sema.types.makeNonNullable(argType)

        guard case let .classType(classType) = sema.types.kind(of: nonNullType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            return false
        }

        if sema.types.nullability(of: argType) != .nonNull {
            var nonNullBody = KIRLoweringEmitContext()
            guard let stringExpr = Self.classToStringExpression(
                argument: argument,
                classSymbol: classSymbol,
                receiverType: nonNullType,
                arena: arena,
                sema: sema,
                interner: interner,
                stringType: stringType
            ) else {
                return false
            }
            nonNullBody.append(contentsOf: stringExpr.instructions)
            appendPrintRaw(stringExpr.value, rawPrintCallee: rawPrintCallee, to: &nonNullBody)
            if isPrintln {
                let newline = appendStringLiteralConst("\n", arena: arena, interner: interner, stringType: stringType, to: &nonNullBody)
                appendPrintRaw(newline, rawPrintCallee: rawPrintCallee, to: &nonNullBody)
            }
            appendUnitResult(result, to: &nonNullBody)

            let nonNullLabel = allocateLabel()
            let endLabel = allocateLabel()

            newBody.append(.jumpIfNotNull(value: argument, target: nonNullLabel))
            let nullString = appendStringLiteralConst("null", arena: arena, interner: interner, stringType: stringType, to: &newBody)
            appendPrintRaw(nullString, rawPrintCallee: rawPrintCallee, to: &newBody)
            if isPrintln {
                let newline = appendStringLiteralConst("\n", arena: arena, interner: interner, stringType: stringType, to: &newBody)
                appendPrintRaw(newline, rawPrintCallee: rawPrintCallee, to: &newBody)
            }
            appendUnitResult(result, to: &newBody)
            newBody.append(.jump(endLabel))

            newBody.append(.label(nonNullLabel))
            newBody.append(contentsOf: nonNullBody)
            newBody.append(.label(endLabel))
            return true
        }

        guard let stringExpr = Self.classToStringExpression(
            argument: argument,
            classSymbol: classSymbol,
            receiverType: nonNullType,
            arena: arena,
            sema: sema,
            interner: interner,
            stringType: stringType
        ) else {
            return false
        }
        newBody.append(contentsOf: stringExpr.instructions)
        appendPrintRaw(stringExpr.value, rawPrintCallee: rawPrintCallee, to: &newBody)
        if isPrintln {
            let newline = appendStringLiteralConst("\n", arena: arena, interner: interner, stringType: stringType, to: &newBody)
            appendPrintRaw(newline, rawPrintCallee: rawPrintCallee, to: &newBody)
        }
        appendUnitResult(result, to: &newBody)
        return true
    }

    private func stringLiteral(
        _ value: String,
        arena: KIRArena,
        interner: StringInterner,
        stringType: TypeID
    ) -> KIRExprID {
        let interned = interner.intern(value)
        let expr = arena.appendExpr(.stringLiteral(interned), type: stringType)
        return expr
    }

    private func appendStringLiteralConst(
        _ value: String,
        arena: KIRArena,
        interner: StringInterner,
        stringType: TypeID,
        to body: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let expr = stringLiteral(value, arena: arena, interner: interner, stringType: stringType)
        body.append(.constValue(result: expr, value: .stringLiteral(interner.intern(value))))
        return expr
    }

    private func appendPrintRaw(
        _ value: KIRExprID,
        rawPrintCallee: InternedString,
        to body: inout KIRLoweringEmitContext
    ) {
        body.append(.call(callee: rawPrintCallee, arguments: [value], result: nil, canThrow: false, isSuperCall: false))
    }

    private func appendUnitResult(_ result: KIRExprID?, to body: inout KIRLoweringEmitContext) {
        if let result {
            body.append(.constValue(result: result, value: .unit))
        }
    }

    private func primitiveToStringExpression(
        argument: KIRExprID,
        arena: KIRArena,
        sema: SemaModule,
        interner: StringInterner,
        stringType: TypeID,
        intType: TypeID,
        newBody: inout KIRLoweringEmitContext
    ) -> KIRExprID? {
        let argType = arena.exprType(argument) ?? inferPrimitiveType(
            argument: argument,
            sema: sema,
            interner: interner,
            newBody: newBody.instructions
        )
        let nonNullType = sema.types.makeNonNullable(argType)
        let kind = sema.types.kind(of: nonNullType)

        // String values should keep flowing through `kotlin.io.println` so the
        // existing String/Any boxing path (and the flat String ABI for virtual
        // dispatch) is preserved; only primitive scalars are rewritten here.
        switch kind {
        case .primitive(let primitive, _):
            let requireNonNull = sema.types.nullability(of: argType) == .nonNull
            let boxingTable = BoxingCalleeTable(interner: interner)
            guard let boxCallee = boxingTable.boxCallee(
                for: argType,
                types: sema.types,
                requireNonNull: requireNonNull
            ) else {
                return nil
            }
            let boxed = arena.appendTemporary(type: intType)
            newBody.append(.call(
                symbol: nil,
                callee: boxCallee,
                arguments: [argument],
                result: boxed,
                canThrow: false,
                thrownResult: nil,
                isSuperCall: false
            ))
            // Wasm uses raw integers for these boxed values. The renderer
            // needs their static tags to recover the Kotlin values.
            let tag: Int64 = switch (primitive, requireNonNull) {
            case (.boolean, _), (.char, _), (.uint, true), (.ulong, true):
                computeAnyFallbackTag(for: argType, sema: sema)
            default:
                1
            }
            return appendAnyToString(
                argument: boxed,
                tag: tag,
                arena: arena,
                intType: intType,
                stringType: stringType,
                anyToStringCallee: interner.intern("kk_any_to_string"),
                newBody: &newBody
            )
        default:
            return nil
        }
    }

    private func appendAnyToString(
        argument: KIRExprID,
        tag: Int64,
        arena: KIRArena,
        intType: TypeID,
        stringType: TypeID,
        anyToStringCallee: InternedString,
        newBody: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let tagExpr = arena.appendExpr(.intLiteral(tag), type: intType)
        newBody.append(.constValue(result: tagExpr, value: .intLiteral(tag)))
        let result = arena.appendTemporary(type: stringType)
        newBody.append(.call(callee: anyToStringCallee, arguments: [argument, tagExpr], result: result, canThrow: false, isSuperCall: false))
        return result
    }

    private func inferPrimitiveType(
        argument: KIRExprID,
        sema: SemaModule,
        interner: StringInterner,
        newBody: [KIRInstruction]
    ) -> TypeID {
        for instruction in newBody.reversed() {
            switch instruction {
            case let .copy(from, to):
                if to == argument {
                    return inferPrimitiveType(
                        argument: from,
                        sema: sema,
                        interner: interner,
                        newBody: newBody
                    )
                }
            case let .call(_, callee, _, result, _, _, _, _):
                if result == argument {
                    let calleeName = interner.resolve(callee)
                    if let primitive = primitiveType(forRuntimeCallee: calleeName) {
                        return sema.types.make(.primitive(primitive, .nonNull))
                    }
                }
            default:
                break
            }
        }
        return sema.types.anyType
    }

    private func primitiveType(forRuntimeCallee calleeName: String) -> PrimitiveType? {
        let unboxMapping: [String: PrimitiveType] = [
            "kk_unbox_char": .char,
            "kk_char_sequence_get": .char,
            "kk_unbox_bool": .boolean,
            "kk_unbox_int": .int,
            "kk_unbox_long": .long,
            "kk_unbox_ulong": .ulong,
            "kk_unbox_float": .float,
            "kk_unbox_double": .double,
        ]
        if let primitive = unboxMapping[calleeName] {
            return primitive
        }
        let boxMapping: [String: PrimitiveType] = [
            "kk_box_char": .char,
            "kk_box_bool": .boolean,
            "kk_box_int": .int,
            "kk_box_byte": .byte,
            "kk_box_short": .short,
            "kk_box_long": .long,
            "kk_box_long_nonnull": .long,
            "kk_box_ulong": .ulong,
            "kk_box_ulong_nonnull": .ulong,
            "kk_box_float": .float,
            "kk_box_double": .double,
            "kk_box_double_nonnull": .double,
        ]
        return boxMapping[calleeName]
    }

    private struct KIRExprWithInstructions {
        let value: KIRExprID
        let instructions: [KIRInstruction]
    }

    private static func classToStringExpression(
        argument: KIRExprID,
        classSymbol: SemanticSymbol,
        receiverType: TypeID,
        arena: KIRArena,
        sema: SemaModule,
        interner: StringInterner,
        stringType: TypeID
    ) -> KIRExprWithInstructions? {
        var instructions: [KIRInstruction] = []

        // HashSet is source-backed for its nominal API (AbstractCollection now
        // provides a real toString() body), but its runtime representation is
        // a RuntimeSetBox without a Kotlin vtable/heap-object identity.
        // Emitting a direct virtual call to that inherited toString() here
        // would dispatch through a vtable the RuntimeSetBox receiver does not
        // have (KSWIFTK-RUNTIME-0001 vtable lookup panic). Skip the
        // optimization and fall back to the generic `Any.toString()` path
        // (kk_any_to_string -> runtimeElementToString), which already knows
        // how to render a RuntimeSetBox.
        let knownNames = KnownCompilerNames(interner: interner)
        if classSymbol.fqName == knownNames.kotlinCollectionsHashSetFQName
            || classSymbol.fqName == [interner.intern("kotlin"), interner.intern("Enum")] {
            return nil
        }
        if classSymbol.fqName == [
            interner.intern("java"), interner.intern("io"), interner.intern("StringWriter"),
        ] {
            // Runtime StringWriter boxes register their raw StringWriter.toString
            // entry in the erased-Any override map. Leave console printing on that
            // path instead of dispatching through a compiler-owned flat String vtable.
            return nil
        }
        if ["ULongRange", "ULongProgression"].contains(where: { name in
            classSymbol.fqName == [
                interner.intern("kotlin"),
                interner.intern("ranges"),
                interner.intern(name),
            ]
        }) {
            // These source-backed range classes are represented by
            // RuntimeRangeBox values without Kotlin vtables. Use the generic
            // Any.toString path, whose runtime formatter handles the box.
            return nil
        }

        // Objects without an own toString() fall back to the generic
        // `println(Any?)` path: since BUG-222 every source-backed object owns a
        // heap singleton with runtime class metadata, so `kk_any_to_string`
        // renders the JVM `Name@hash` identity (and any inherited/registered
        // toString override) instead of the bare simple name. An explicitly
        // declared (or synthesized, e.g. data object) toString() must still be
        // called directly, just like it is for an ordinary class.
        if classSymbol.kind == .object {
            let toStringName = interner.intern("toString")
            let toStringFQName = classSymbol.fqName + [toStringName]
            let toStringSymbol: SymbolID? = sema.symbols.lookupAll(fqName: toStringFQName).first { id in
                guard let sym = sema.symbols.symbol(id),
                      sym.kind == .function
                else {
                    return false
                }
                let sig = sema.symbols.functionSignature(for: id)
                return sig?.parameterTypes.isEmpty ?? true
            }

            if let toStringSym = toStringSymbol,
               let sym = sema.symbols.symbol(toStringSym),
               !isSyntheticAnyToStringSymbol(sym, interner: interner)
            {
                let externalLinkName = sema.symbols.externalLinkName(for: toStringSym)
                let toStringCallee: InternedString = if let externalLinkName, !externalLinkName.isEmpty {
                    interner.intern(externalLinkName)
                } else {
                    toStringName
                }
                let toStringResult = arena.appendTemporary(type: stringType)
                instructions.append(.call(
                    symbol: toStringSym,
                    callee: toStringCallee,
                    arguments: [argument],
                    result: toStringResult,
                    canThrow: false,
                    isSuperCall: false
                ))
                return KIRExprWithInstructions(value: toStringResult, instructions: instructions)
            }

            return nil
        }

        // Enum classes default to the synthesized $enumOrdinalToName$ helper,
        // but BUG-A/BUG-Planet: a user `toString()` override (class-level or
        // reached through the entry-dispatch helper) must take precedence --
        // otherwise `println(Op.MUL)` prints "MUL" instead of "times".
        if classSymbol.kind == .enumClass {
            let helperName: InternedString
            let helperSymbol: SymbolID?
            if let override = enumToStringOverrideHelper(for: classSymbol, symbols: sema.symbols, interner: interner) {
                helperName = override.name
                helperSymbol = override.symbol
            } else if let fallbackSymbol = enumNameHelperSymbol(for: classSymbol, sema: sema, interner: interner) {
                helperName = NameMangler.enumOrdinalToNameHelperName(for: classSymbol, interner: interner)
                helperSymbol = fallbackSymbol
            } else {
                helperName = interner.intern("")
                helperSymbol = nil
            }
            if let helperSymbol {
                let result = arena.appendTemporary(type: stringType)
                instructions.append(.call(
                    symbol: helperSymbol,
                    callee: helperName,
                    arguments: [argument],
                    result: result,
                    canThrow: false,
                    isSuperCall: false
                ))
                return KIRExprWithInstructions(value: result, instructions: instructions)
            }
        }

        let toStringName = interner.intern("toString")
        guard let toStringSym = resolveClassToStringSymbol(
            for: classSymbol.id,
            sema: sema,
            interner: interner
        ) else {
            return nil
        }

        let externalLinkName = sema.symbols.externalLinkName(for: toStringSym)
        let toStringCallee: InternedString = if let externalLinkName, !externalLinkName.isEmpty {
            interner.intern(externalLinkName)
        } else {
            toStringName
        }
        let toStringResult = arena.appendTemporary(type: stringType)
        // A `V?`/erased value-class slot carries the tagged or nominal box,
        // but the member ABI expects the unboxed payload — normalize before
        // the direct call or a `toString()` that inspects its payload
        // re-renders its own wrapper (`IC(s=IC(s=…))`, KUU-3902). The unbox
        // callees are idempotent, so already-unboxed receivers pass through.
        let callReceiver = unboxedValueClassReceiverExpr(
            value: argument,
            receiverType: receiverType,
            types: sema.types,
            symbols: sema.symbols,
            interner: interner,
            arena: arena,
            into: &instructions
        )
        // A base-typed receiver holding a derived instance (e.g. `val a: Animal
        // = Dog()`) must call the *runtime* type's override, not classSymbol's
        // own -- resolveVirtualDispatchKind returns the vtable/itable slot for
        // that when toString is overridable; a direct .call is only correct
        // when the class is effectively final (no subtypes).
        if let dispatchKind = resolveVirtualDispatchKind(
            callee: toStringSym, receiverTypeID: receiverType, sema: sema, interner: interner
        ) {
            instructions.append(.virtualCall(
                symbol: toStringSym,
                callee: toStringCallee,
                receiver: callReceiver,
                arguments: [],
                result: toStringResult,
                canThrow: false,
                dispatch: dispatchKind
            ))
        } else {
            instructions.append(.call(
                symbol: toStringSym,
                callee: toStringCallee,
                arguments: [callReceiver],
                result: toStringResult,
                canThrow: false,
                isSuperCall: false
            ))
        }
        return KIRExprWithInstructions(value: toStringResult, instructions: instructions)
    }

    private static func enumNameHelperSymbol(
        for classSymbol: SemanticSymbol,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        let helperName = NameMangler.enumOrdinalToNameHelperName(for: classSymbol, interner: interner)
        let fqName = classSymbol.fqName + [helperName]
        return sema.symbols.lookupAll(fqName: fqName).first { id in
            sema.symbols.symbol(id).map { $0.kind == .function } ?? false
        }
    }

    private static func maxLabelNumber(in body: [KIRInstruction]) -> Int32 {
        var maxLabel: Int32 = -1
        for instruction in body {
            if case let .label(n) = instruction {
                maxLabel = max(maxLabel, n)
            }
        }
        return maxLabel
    }
}
