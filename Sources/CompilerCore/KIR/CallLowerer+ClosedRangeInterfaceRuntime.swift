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
        // user/project member on the exact same nominal receiver.
        guard !isUserOwnedExactNominalVirtualMember(
            callee: chosenCallee, receiverType: receiverType,
            sema: sema, sourceManager: driver.ctx.sourceManager
        ) else { return nil }
        return interner.intern(linkName)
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
