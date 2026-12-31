extension CallLowerer {
    private static let closedRangeInterfaceMembers: [String: (operation: UInt8, isProperty: Bool)] = [
        "start": (1, true),
        "endInclusive": (2, true),
        "endExclusive": (3, true),
        "contains": (4, false),
        "isEmpty": (5, false),
        "lessThanOrEquals": (6, false),
    ]

    func closedRangeInterfaceRuntimeName(
        memberName: String,
        receiverExpr: ExprID,
        receiverType: TypeID,
        chosenCallee: SymbolID?,
        requireLinkedOpenEndRangeMember: Bool = false,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        guard let member = Self.closedRangeInterfaceMembers[memberName] else { return nil }

        let bindings = sema.bindings
        let types = sema.types
        let symbols = sema.symbols
        let rangesPackage = [interner.intern("kotlin"), interner.intern("ranges")]
        let openEndRange = rangesPackage + [interner.intern("OpenEndRange")]
        let receiverSymbol = bindings.identifierSymbol(for: receiverExpr)
        let nominalOpenEndRange: Bool
        let nominalElement: TypeID?
        let closedElement: TypeID?
        if case let .classType(receiver) = types.kind(of: types.makeNonNullable(receiverType)) {
            nominalOpenEndRange = symbols.symbol(receiver.classSymbol)?.fqName == openEndRange
            nominalElement = (receiver.args.first?.projectionComponents.type).map(types.makeNonNullable)
            let closedRange = symbols.lookup(fqName: rangesPackage + [interner.intern("ClosedRange")])
            let closedArgs = closedRange.flatMap {
                types.liftedNominalSupertypeArgs(
                    from: receiver.classSymbol, childArgs: receiver.args, to: $0
                )
            }
            closedElement = closedArgs?.first?.projectionComponents.type
        } else {
            nominalOpenEndRange = false
            nominalElement = nil
            closedElement = nil
        }

        let callee = chosenCallee.flatMap(symbols.symbol)
        let calleeParentID = chosenCallee.flatMap(symbols.parentSymbol(for:))
        let calleeParent = calleeParentID.flatMap(symbols.symbol)
        let signature = chosenCallee.flatMap(symbols.functionSignature(for:))
        if requireLinkedOpenEndRangeMember {
            // Safe calls sharing the direct representation bridge must still
            // preserve unrelated external links and source extension bindings.
            guard nominalOpenEndRange,
                  callee?.kind == .function,
                  calleeParent?.fqName == openEndRange,
                  Self.isNominalRangeMember(callee, owner: calleeParent),
                  signature?.receiverType != nil,
                  !Self.isSourceBackedLinkName(chosenCallee.flatMap(symbols.externalLinkName(for:)))
            else { return nil }
        }
        let expressionElement = bindings.floatingPointRangeElementType(forExpr: receiverExpr)
        let symbolElement = receiverSymbol.flatMap(bindings.floatingPointRangeElementType(forSymbol:))
        let isFloatingRange = expressionElement != nil || symbolElement != nil
            || (nominalOpenEndRange && (nominalElement == types.floatType || nominalElement == types.doubleType))
        let runtimeRange = closedElement != nil && MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: receiverExpr, receiverType: receiverType, sema: sema, interner: interner
        ) != nil
        if memberName == "contains", isFloatingRange || runtimeRange,
           let callee, signature?.receiverType != nil,
           !Self.isNominalRangeMember(callee, owner: calleeParent)
        {
            if callee.fqName != rangesPackage + [callee.name] {
                return nil
            }
            // A user may declare an extension in kotlin.ranges. The package
            // spelling alone cannot authorize substituting a numeric ABI for
            // the selected source body, even on a marked scalar range.
            if !callee.flags.contains(.importedLibrary),
               let declSite = callee.declSite,
               driver.ctx.sourceManager?.origin(of: symbols.sourceFileID(for: callee.id) ?? declSite.start.file) == .user
            {
                return nil
            }
        }
        let parameter = signature?.parameterTypes.first
        let primitiveParameter = parameter.map {
            if case .primitive = types.kind(of: $0) { return true }
            return false
        } ?? false
        let property = chosenCallee.flatMap(symbols.accessorOwnerProperty(for:))
            ?? (callee?.kind == .property ? chosenCallee : nil)
            ?? (calleeParent?.kind == .property ? calleeParentID : nil)
        // A selected callable is not an endpoint property just because it
        // shares its spelling. Unbound bootstrap property reads still bridge.
        if member.isProperty, callee != nil, property == nil {
            return nil
        }
        let propertyOwner = property.flatMap(symbols.parentSymbol(for:)).flatMap(symbols.symbol)
        let input = ClosedRangeInterfaceDispatchInput(
            member: member.operation,
            expressionRange: bindings.isRangeExpr(receiverExpr),
            symbolRange: receiverSymbol.map(bindings.isRangeSymbol) ?? false,
            openFloatingRange: bindings.isOpenFloatingPointRangeExpr(receiverExpr),
            nominalOpenEndRange: nominalOpenEndRange,
            nominalElement: Self.rangeTypeHandle(nominalElement),
            expressionElement: Self.rangeTypeHandle(expressionElement),
            symbolElement: Self.rangeTypeHandle(symbolElement),
            closedElement: Self.rangeTypeHandle(closedElement),
            nonNullClosedElement: Self.rangeTypeHandle(closedElement.map(types.makeNonNullable)),
            runtimeRange: runtimeRange,
            hasCallee: chosenCallee != nil,
            openEndRangeProperty: propertyOwner?.fqName == openEndRange,
            nonNullParameter: Self.rangeTypeHandle(parameter.map(types.makeNonNullable)),
            primitiveParameter: primitiveParameter,
            extensionReceiver: signature?.receiverType != nil && callee != nil,
            nominalMember: Self.isNominalRangeMember(callee, owner: calleeParent),
            sourceBackedCallee: Self.isSourceBackedLinkName(chosenCallee.flatMap(symbols.externalLinkName(for:))),
            floatType: Self.rangeTypeHandle(types.floatType),
            doubleType: Self.rangeTypeHandle(types.doubleType),
            ulongType: Self.rangeTypeHandle(types.ulongType)
        )
        guard let linkName = LeanParser.closedRangeInterfaceLinkName(input) else { return nil }
        // A typed carrier match cannot override an actual selected ordinary
        // user/project member on a proven nominal receiver.
        guard !isUserOwnedNominalVirtualMember(
            callee: chosenCallee, receiverType: receiverType,
            sema: sema, sourceManager: driver.ctx.sourceManager
        ) else { return nil }
        return interner.intern(linkName)
    }

    func emitIntRangeBoxProbe<C: RangeReplaceableCollection>(
        receiverID: KIRExprID,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID,
        canThrow: Bool,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout C
    ) -> Int32 where C.Element == KIRInstruction {
        let probed = arena.appendTemporary(type: sema.types.nullableAnyType)
        instructions.append(.call(
            callee: interner.intern("__kk_int_range_box_or_null"),
            arguments: [receiverID], result: probed, canThrow: false
        ))
        let null = emitConstant(.null, type: sema.types.nullableAnyType, arena: arena, into: &instructions)
        let interfaceLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        instructions.append(.jumpIfEqual(lhs: probed, rhs: null, target: interfaceLabel))
        instructions.append(.call(callee: callee, arguments: arguments, result: result, canThrow: canThrow))
        instructions.append(.jump(endLabel))
        instructions.append(.label(interfaceLabel))
        return endLabel
    }

    func emitLinkedOpenRangeDispatch<C: RangeReplaceableCollection>(
        chosenCallee: SymbolID?,
        receiverExpr: ExprID,
        receiverType: TypeID,
        receiverID: KIRExprID,
        ast: ASTModule?,
        arguments: [KIRExprID],
        result: KIRExprID,
        isSuperCall: Bool = false,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout C
    ) -> Bool where C.Element == KIRInstruction {
        let types = sema.types
        let symbols = sema.symbols
        guard !isSuperCall,
              case let .classType(receiver) = types.kind(of: types.makeNonNullable(receiverType)),
              receiver.args.count == 1,
              case let .invariant(element)? = receiver.args.first,
              element == types.intType || element == types.floatType || element == types.doubleType,
              let chosenCallee, let callee = symbols.symbol(chosenCallee), callee.kind == .function,
              let ownerID = symbols.parentSymbol(for: chosenCallee),
              ownerID == receiver.classSymbol,
              let owner = symbols.symbol(ownerID), owner.kind == .interface,
              owner.fqName == KnownCompilerNames(interner: interner).kotlinRangesOpenEndRangeFQName,
              Self.isNominalRangeMember(callee, owner: owner),
              isBundledOpenRangeDeclaration(callee, sema: sema),
              isBundledOpenRangeDeclaration(owner, sema: sema),
              let signature = symbols.functionSignature(for: chosenCallee),
              signature.receiverType != nil, !signature.isSuspend, signature.returnType == types.booleanType,
              let link = symbols.externalLinkName(for: chosenCallee),
              arguments.first == receiverID
        else { return false }
        let member = interner.resolve(callee.name)
        guard (member == "contains" && link == "__kk_range_contains" && signature.parameterTypes.count == 1 && arguments.count == 2)
                || (member == "isEmpty" && link == "__kk_range_isEmpty" && signature.parameterTypes.isEmpty && arguments.count == 1),
              let dispatch = resolveVirtualDispatch(
                  callee: chosenCallee, receiverTypeID: receiverType, sema: sema, interner: interner
              ),
              case .itableDynamic = dispatch
        else { return false }
        if isProvenImmediateFloatingOpenRangeFactory(
            receiverExpr: receiverExpr, receiverID: receiverID, element: element,
            ast: ast, sema: sema, interner: interner, instructions: instructions
        ) {
            return false
        }
        let valueType = arguments.dropFirst().first.flatMap(arena.exprType)
        guard member != "contains" || valueType != nil else { return false }
        let probeEndLabel: Int32
        if element == types.intType {
            probeEndLabel = emitIntRangeBoxProbe(
                receiverID: receiverID, callee: interner.intern(link), arguments: arguments,
                result: result, canThrow: false, sema: sema, arena: arena,
                interner: interner, instructions: &instructions
            )
        } else {
            guard let end = emitFloatingPointRangeMemberProbe(
                chosenCallee: chosenCallee, receiverID: receiverID,
                arguments: arguments, result: result, sema: sema, arena: arena, interner: interner,
                linkedOpenEndRange: true, instructions: &instructions
            ) else { return false }
            probeEndLabel = end
        }
        var virtualArguments = Array(arguments.dropFirst())
        if let valueType, let value = virtualArguments.first {
            // The external declaration's direct ABI is not the erased
            // Kotlin interface ABI. Box the value only on the virtual arm.
            virtualArguments[0] = boxValueForAnySlot(
                value, sourceType: valueType, types: types, symbols: symbols,
                interner: interner, arena: arena, requireNonNull: true,
                sema: sema, into: &instructions
            )
        }
        instructions.append(.virtualCall(
            symbol: chosenCallee, callee: callee.name, receiver: receiverID,
            arguments: virtualArguments, result: result,
            canThrow: true, dispatch: dispatch
        ))
        instructions.append(.label(probeEndLabel))
        return true
    }

    // A range mark on a parameter, receiver, local or returned value is
    // semantic classification, not a native-box guarantee. Check the
    // actual unique producer of an immediate builtin open factory.
    func isProvenImmediateFloatingOpenRangeFactory<C: Collection>(
        receiverExpr: ExprID, receiverID: KIRExprID, element: TypeID,
        ast: ASTModule?, sema: SemaModule, interner: StringInterner,
        instructions: C
    ) -> Bool where C.Element == KIRInstruction {
        let bindings = sema.bindings
        let types = sema.types
        guard element == types.floatType || element == types.doubleType else { return false }
        if case .binary(.rangeUntil, _, _, _)? = ast?.arena.expr(receiverExpr),
           bindings.isOpenFloatingPointRangeExpr(receiverExpr),
           bindings.floatingPointRangeElementType(forExpr: receiverExpr) == element
        {
            let factory = element == types.floatType
                ? KIRRuntimeRangeFactory.floatOpen : KIRRuntimeRangeFactory.doubleOpen
            let factoryName = interner.intern(factory.rawValue)
            var producerCount = 0
            var isFactory = false
            for instruction in instructions {
                InlineDefinedExprIndex.forEachDefinedExpr(of: instruction) {
                    if $0 == receiverID { producerCount += 1 }
                }
                if case let .call(symbol, callee, values, destination, canThrow, thrown, _, _) = instruction,
                   symbol == nil, callee == factoryName, values.count == 2,
                   destination == receiverID, !canThrow, thrown == nil
                {
                    isFactory = true
                }
            }
            return producerCount == 1 && isFactory
        }
        return false
    }

    func isBundledOpenRangeDeclaration(_ declaration: SemanticSymbol, sema: SemaModule) -> Bool {
        if declaration.flags.contains(.importedLibrary) {
            return sema.symbols.isImportedStdlibSymbol(declaration.id)
        }
        guard let source = sema.symbols.sourceFileID(for: declaration.id) ?? declaration.declSite?.start.file
        else { return false }
        return driver.ctx.sourceManager?.origin(of: source)?.isBundledStdlib == true
    }

    private static func rangeTypeHandle(_ type: TypeID?) -> UInt64 {
        type.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 } ?? 0
    }

    private static func isNominalRangeMember(_ callee: SemanticSymbol?, owner: SemanticSymbol?) -> Bool {
        guard let callee, let owner else { return false }
        switch owner.kind {
        case .class, .interface, .object, .enumClass, .annotationClass:
            return callee.fqName == owner.fqName + [callee.name]
        default:
            return false
        }
    }
}
