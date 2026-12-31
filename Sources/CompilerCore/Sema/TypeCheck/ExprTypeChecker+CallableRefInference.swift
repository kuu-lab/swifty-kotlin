
extension ExprTypeChecker {
    private func eligibleExtensionReferenceSignature(
        _ symbolID: SymbolID,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> (signature: FunctionSignature, declaredReceiver: TypeID)? {
        guard let symbol = ctx.cachedSymbol(symbolID),
              symbol.kind == .function,
              !(symbol.flags.contains(.expectDeclaration)
                  && sema.symbols.actualSymbol(for: symbolID) != nil),
              sema.symbols.memberExtensionOwnerSymbol(for: symbolID) == nil,
              driver.helpers.declaresExtensionReceiver(symbolID, sema: sema, interner: interner),
              let signature = sema.symbols.functionSignature(for: symbolID),
              let declaredReceiver = signature.receiverType
        else { return nil }
        return (signature, declaredReceiver)
    }

    private func lookupExtensionReferenceCandidates(
        named member: InternedString,
        ctx: TypeInferenceContext,
        localSymbol: () -> SymbolID?,
        matching predicate: (SymbolID) -> Bool
    ) -> [SymbolID] {
        let localExtensionCandidates = ctx.scope.lookup(member, matching: { symbolID in
            ctx.cachedSymbol(symbolID)?.flags.contains(.localFunction) == true
                && predicate(symbolID)
        })
        if !localExtensionCandidates.isEmpty {
            return localExtensionCandidates
        }
        if let local = localSymbol(),
           ctx.cachedSymbol(local)?.flags.contains(.localFunction) == true,
           predicate(local)
        {
            return [local]
        }
        return ctx.scope.lookup(member, matching: predicate)
    }

    private func visibleConstructorCandidates(
        of classSymbol: SemanticSymbol,
        ctx: TypeInferenceContext
    ) -> [SymbolID]? {
        guard !classSymbol.flags.contains(.abstractType) else {
            return nil
        }
        let ctorSymbols = ctx.sema.symbols.lookupAll(
            fqName: classSymbol.fqName + [ctx.interner.intern("<init>")]
        )
        guard !ctorSymbols.isEmpty else {
            return nil
        }
        return ctx.filterByVisibility(ctorSymbols).0
    }

    private func visibleInnerConstructorCandidates(
        named member: InternedString, receiverType: TypeID, ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        let innerConstructors = driver.helpers.collectInnerClassConstructorCandidates(
            named: member, receiverType: receiverType, sema: sema, interner: ctx.interner
        )
        return ctx.filterByVisibility(innerConstructors).0.filter { constructor in
            guard let innerClassID = sema.symbols.parentSymbol(for: constructor),
                  let innerClass = ctx.cachedSymbol(innerClassID),
                  innerClass.kind == .class,
                  innerClass.flags.contains(.innerClass),
                  !innerClass.flags.contains(.abstractType)
            else {
                return false
            }
            return !ctx.filterByVisibility([innerClassID]).0.isEmpty
        }
    }

    private func bindCallableReferenceBinding(
        _ expression: ExprID, target: SymbolID, specialization: ContextualCallableReferenceBinding,
        range: SourceRange, ctx: TypeInferenceContext, requiresFunctionConversion: Bool = false,
        dispatchReceiverSymbol: SymbolID? = nil
    ) {
        guard let signature = ctx.sema.symbols.functionSignature(for: target) else { return }
        for index in signature.reifiedTypeParameterIndices.sorted() where index < specialization.typeArguments.count {
            if case let .typeParam(parameter) = ctx.sema.types.kind(of: specialization.typeArguments[index]),
               ctx.sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) != true {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-REIFIED", "Cannot use an unreified type parameter as a reified type argument.", range: range
                )
            }
        }
        ctx.sema.bindings.bindCallableReference(expression, binding: CallBinding(
            chosenCallee: target,
            substitutedTypeArguments: specialization.typeArguments,
            parameterMapping: specialization.parameterMapping,
            defaultArgumentOwner: specialization.defaultArgumentOwner,
            dispatchReceiverSymbol: dispatchReceiverSymbol,
            isCallableReferenceAdapter: specialization.requiresAdapter || requiresFunctionConversion,
            hidesKCallable: specialization.isSignatureAdapted || requiresFunctionConversion,
            boundContextParameterTypes: specialization.boundContextParameterTypes
        ))
    }

    private func callableReferenceReturnRequiresBoxing(
        resultType: TypeID,
        expectedFunctionType: TypeID,
        sema: SemaModule
    ) -> Bool {
        guard case let .functionType(result) = sema.types.kind(of: resultType),
              case let .functionType(expected) = sema.types.kind(of: expectedFunctionType),
              result.isSuspend == expected.isSuspend
        else {
            return false
        }
        let isValueRepresentation = switch sema.types.kind(of: result.returnType) {
        case .unit, .primitive(_, .nonNull), .stringStruct(.nonNull):
            true
        default:
            false
        }
        guard isValueRepresentation else {
            return false
        }
        let expectedKind = sema.types.kind(of: expected.returnType)
        if case .typeParam = expectedKind {
            return true
        }
        if sema.types.makeNonNullable(expected.returnType) == sema.types.anyType {
            return true
        }
        guard case let .classType(classType) = expectedKind else {
            return false
        }
        return !(classType.nullability == .nonNull
            && sema.symbols.symbol(classType.classSymbol)?.kind == .enumClass)
    }

    private func enumCompanionValueOfCallableReference(
        named member: InternedString,
        receiverType: TypeID,
        isUnboundTypeReceiver: Bool,
        ctx: TypeInferenceContext
    ) -> (receiverType: TypeID, candidates: [SymbolID])? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard isUnboundTypeReceiver,
              member == interner.intern("valueOf"),
              let (_, enumSymbol) = resolveClassTypeSymbol(receiverType, sema: sema),
              enumSymbol.kind == .enumClass,
              let companionSymbol = sema.symbols.companionObjectSymbol(for: enumSymbol.id)
        else {
            return nil
        }

        let companionType = sema.symbols.propertyType(for: companionSymbol)
            ?? sema.types.make(.classType(ClassType(
                classSymbol: companionSymbol,
                args: [],
                nullability: .nonNull
            )))
        let candidates = driver.helpers.collectMemberFunctionCandidates(
            named: member,
            receiverType: companionType,
            sema: sema,
            interner: interner
        )
        guard !candidates.isEmpty else { return nil }
        return (companionType, candidates)
    }

    private func companionMemberCallableReference(
        named member: InternedString,
        receiverType: TypeID,
        isUnboundTypeReceiver: Bool,
        ctx: TypeInferenceContext
    ) -> (receiverType: TypeID, candidates: [SymbolID])? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard isUnboundTypeReceiver,
              let (_, ownerSymbol) = resolveClassTypeSymbol(receiverType, sema: sema)
        else {
            return nil
        }

        let companionSymbol = sema.symbols.companionBlockObjectSymbol(
            for: ownerSymbol.id,
            interner: interner
        ) ?? sema.symbols.companionObjectSymbol(for: ownerSymbol.id)
            ?? sema.symbols.actualSymbol(for: ownerSymbol.id).flatMap {
                sema.symbols.companionBlockObjectSymbol(for: $0, interner: interner)
                    ?? sema.symbols.companionObjectSymbol(for: $0)
            }
        guard let companionSymbol else { return nil }

        let companionType = sema.symbols.propertyType(for: companionSymbol)
            ?? sema.types.make(.classType(ClassType(
                classSymbol: companionSymbol,
                args: [],
                nullability: .nonNull
            )))
        let candidates = driver.helpers.collectMemberFunctionCandidates(
            named: member,
            receiverType: companionType,
            sema: sema,
            interner: interner
        ).filter { candidate in
            !driver.helpers.declaresExtensionReceiver(
                candidate,
                sema: sema,
                interner: interner
            )
        }
        guard !candidates.isEmpty else { return nil }
        return (companionType, candidates)
    }

    private func importedCompanionExtensionReceiverSymbol(
        for candidate: SymbolID,
        member: InternedString,
        ctx: TypeInferenceContext
    ) -> SymbolID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard let file = ctx.currentASTFile,
              let signature = sema.symbols.functionSignature(for: candidate),
              let declaredReceiver = signature.receiverType,
              driver.helpers.declaresExtensionReceiver(
                  candidate, sema: sema, interner: interner
              ),
              let receiverSymbol = driver.helpers.nominalSymbol(
                  of: sema.types.makeNonNullable(declaredReceiver),
                  types: sema.types
              )
        else {
            return nil
        }
        let companionSymbol = sema.symbols.actualSymbol(for: receiverSymbol) ?? receiverSymbol
        guard let receiverInfo = ctx.cachedSymbol(companionSymbol),
              receiverInfo.kind == .object,
              let ownerClass = sema.symbols.parentSymbol(for: companionSymbol),
              sema.symbols.companionObjectSymbol(for: ownerClass) == companionSymbol
        else {
            return nil
        }
        return file.imports.contains { importDecl in
            guard !importDecl.isWildcard,
                  (importDecl.alias ?? importDecl.path.last) == member,
                  importDecl.path.count > 1,
                  sema.symbols.lookupAll(fqName: Array(importDecl.path.dropLast()))
                      .contains(companionSymbol)
            else {
                return false
            }
            return true
        } ? companionSymbol : nil
    }

    private func classNameCompanionCallableReferenceReceiverType(
        for unboundClassType: TypeID,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard let (_, ownerSymbol) = resolveClassTypeSymbol(unboundClassType, sema: sema)
        else {
            return nil
        }
        let companionSymbol = sema.symbols.companionBlockObjectSymbol(
            for: ownerSymbol.id,
            interner: interner
        ) ?? sema.symbols.companionObjectSymbol(for: ownerSymbol.id)
            ?? sema.symbols.actualSymbol(for: ownerSymbol.id).flatMap {
                sema.symbols.companionBlockObjectSymbol(for: $0, interner: interner)
                    ?? sema.symbols.companionObjectSymbol(for: $0)
            }
        guard let companionSymbol else { return nil }
        return sema.symbols.propertyType(for: companionSymbol)
            ?? sema.types.make(.classType(ClassType(
                classSymbol: companionSymbol,
                args: [],
                nullability: .nonNull
            )))
    }

    func inferCallableRefExpr(
        _ id: ExprID,
        receiver: ExprID?,
        member: InternedString,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        isSamConversionArgument: Bool
    ) -> TypeID {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        let availableContextReceiverTypes = ctx.contextReceiverTypes
            + ctx.implicitReceiverStack.map(\.type)
            + ctx.outerReceiverTypes.map(\.type)
            + (ctx.implicitReceiverType.map { [$0] } ?? [])
        let functionInferenceParameters = ctx.callableReferenceInferenceParameters.filter {
            sema.types.nominalOwner(ofTypeParameter: $0) == nil
        }
        let outerSymbols = Set(locals.values.map(\.symbol))
        sema.bindings.bindCallableReference(id, binding: nil)

        if let expectedType, sema.types.nominalFunctionType(for: expectedType) != nil {
            sema.bindings.bindNominalFunctionExpectedType(id, type: expectedType)
        }

        if member == knownNames.className,
           let receiverTypeRef = ast.arena.callableRefReceiverTypeRef(for: id)
        {
            return inferExplicitArrayClassRef(
                id, receiverTypeRef: receiverTypeRef, range: range, ctx: ctx
            )
        }

        if member == knownNames.className,
           let receiver,
           case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
           locals[receiverName] == nil
        {
            if let result = inferClassRefExpr(
                id, receiver: receiver, receiverName: receiverName,
                range: range, ctx: ctx, locals: &locals
            ) {
                return result
            }
        }

        if member == knownNames.className,
           let receiver
        {
            var classRefContext = ctx
            if let result = inferQualifiedClassRefExpr(
                id, receiver: receiver, range: range, ctx: &classRefContext, locals: locals
            ) {
                return result
            }
            return inferExprReceiverClassRef(
                id, receiver: receiver, range: range, ctx: classRefContext, locals: &locals
            )
        }

        // `plus`/`times` on a primitive numeric receiver are a table-driven
        // type-inference special case (tryInferRegularMemberCallPrimitiveSpecials),
        // not a real member declaration -- ordinary candidate lookup below
        // (`.function || .constructor` on `member`) always comes up empty for
        // them. Handled first and unconditionally: unlike `Type::member`, a
        // primitive receiver name never introduces real function/constructor
        // candidates that this could shadow.
        if let receiver,
           ast.arena.callableRefReceiverTypeRef(for: id) == nil,
           let receiverName = primitiveCallableRefReceiverName(
               receiver, ctx: ctx, locals: locals
           ),
           let result = inferPrimitiveOperatorCallableRefExpr(
               id, receiverName: receiverName, member: member,
               expectedType: expectedType, range: range, ctx: ctx
           )
        {
            return result
        }

        if let receiver,
           ast.arena.callableRefReceiverTypeRef(for: id) == nil,
           let receiverName = primitiveCallableRefReceiverName(
               receiver, ctx: ctx, locals: locals
           ),
           let result = inferPrimitiveUnaryOperatorCallableRefExpr(
               id, receiverName: receiverName, member: member,
               expectedType: expectedType, range: range, ctx: ctx
           )
        {
            return result
        }

        var unboundClassType: TypeID?
        var qualifiedValueContext: TypeInferenceContext?
        if let receiverTypeRef = ast.arena.callableRefReceiverTypeRef(for: id) {
            unboundClassType = driver.helpers.resolveTypeRef(
                receiverTypeRef,
                ast: ast,
                sema: sema,
                interner: interner,
                scope: ctx.scope,
                diagnostics: ctx.sema.diagnostics,
                inferenceContext: ctx,
                usageRange: range
            )
            if let unboundClassType {
                let argumentCounts: (expected: Int, actual: Int)?
                if case let .classType(owner) = sema.types.kind(of: unboundClassType) {
                    argumentCounts = (sema.types.nominalTypeParameterSymbols(for: owner.classSymbol).count, owner.args.count)
                } else if let namedType = ast.arena.typeRef(receiverTypeRef)?.namedType,
                          let name = namedType.path.last,
                          driver.helpers.resolveBuiltinTypeName(name, types: sema.types, interner: interner) != nil
                {
                    argumentCounts = (0, namedType.args.count)
                } else {
                    argumentCounts = nil
                }
                if let argumentCounts, argumentCounts.expected != argumentCounts.actual {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0062",
                        "Type argument count mismatch: expected \(argumentCounts.expected) but got \(argumentCounts.actual).",
                        range: range
                    )
                    return driver.helpers.bindAndReturnErrorType(id, sema: sema)
                }
            }
        } else if let receiver,
           case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
           let local = locals[receiverName],
           let symbol = sema.symbols.symbol(local.symbol),
           (symbol.kind == .class || symbol.kind == .interface || symbol.kind == .enumClass || symbol.kind == .typeAlias)
        {
            unboundClassType = symbol.kind == .typeAlias ? zeroParameterAliasReceiverType(symbol, ctx: ctx, allowFunctionType: true) : local.type
        } else if let receiver,
           case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
           locals[receiverName] == nil
        {
            let allCandidateIDs = ctx.cachedScopeLookup(receiverName)
            for candidateID in allCandidateIDs {
                guard let sym = ctx.cachedSymbol(candidateID) else { continue }
                if sym.kind == .typeAlias,
                   ctx.filterByVisibility([candidateID], usageRange: range).visible.contains(candidateID),
                   let expanded = zeroParameterAliasReceiverType(sym, ctx: ctx, allowFunctionType: true)
                {
                    unboundClassType = expanded
                    break
                }
                guard sym.kind == .class || sym.kind == .interface || sym.kind == .enumClass else { continue }
                // Primitive class names are represented by dedicated primitive
                // TypeIDs at expression sites. Keep that representation here so
                // member lookup also probes package-level extensions such as
                // `Char::titlecase` in kotlin.text. Only the kotlin builtin
                // anchor itself maps to a primitive; a user classifier that
                // merely shares the short name (foo.Int) keeps its class type
                // (KUU-4163).
                let isKotlinBuiltinAnchor = sym.fqName == [interner.intern("kotlin"), sym.name]
                if isKotlinBuiltinAnchor, let primitive = driver.builtinTypeNamesCache.primitiveType(for: sym.name) {
                    unboundClassType = sema.types.make(.primitive(primitive, .nonNull))
                } else if isKotlinBuiltinAnchor, let builtin = driver.builtinTypeNamesCache.resolveBuiltinType(sym.name, types: sema.types) {
                    unboundClassType = builtin
                } else {
                    unboundClassType = sema.types.make(
                        .classType(ClassType(classSymbol: sym.id, args: [], nullability: .nonNull))
                    )
                }
                break
            }

            if unboundClassType == nil {
                if let primitive = driver.builtinTypeNamesCache.primitiveType(for: receiverName) {
                    unboundClassType = sema.types.make(.primitive(primitive, .nonNull))
                } else if let builtin = driver.builtinTypeNamesCache.resolveBuiltinType(receiverName, types: sema.types) {
                    unboundClassType = builtin
                }
            }
        } else if let receiver, case .memberCall = ast.arena.expr(receiver) {
            var qualifiedContext = ctx
            if let qualifiedAlias = resolveQualifiedClassifierReceiver(
                id, receiver: receiver, range: range, ctx: &qualifiedContext, locals: locals,
                resolveFinalAlias: { self.zeroParameterAliasReceiverType($0, ctx: ctx) }
            ) {
                if qualifiedAlias == sema.types.errorType { return qualifiedAlias }
                unboundClassType = qualifiedAlias
            } else if qualifiedContext.classLiteralValueRoot != nil {
                // The ordinary qualified traversal chose a value at the root.
                // Carry the same scoped marker as the class-literal path so
                // expression inference cannot reinterpret it as a package.
                qualifiedValueContext = qualifiedContext
            }
        }

        let receiverType: TypeID?
        if let receiver, let unboundClassType {
            sema.bindings.bindExprType(receiver, type: unboundClassType)
            if let (_, symbol) = resolveClassTypeSymbol(unboundClassType, sema: sema) {
                sema.bindings.bindIdentifier(receiver, symbol: symbol.id)
            }
            receiverType = unboundClassType
        } else if let receiver {
            let inferredReceiverType = driver.inferExpr(
                receiver, ctx: qualifiedValueContext ?? ctx, locals: &locals, expectedType: nil
            )
            // A qualified classifier such as `A.B` is parsed as a member
            // expression before `::` is recognized. Its final identifier is
            // nevertheless bound to the nested classifier symbol; preserve
            // that type receiver as unbound instead of capturing it as a value.
            // A labeled `this@Owner` also binds to its owning class symbol, but
            // it is still a value receiver and must be captured for a bound
            // callable reference such as `this@Outer::greet`.
            if case .thisRef = ast.arena.expr(receiver) {
            } else if let symbolID = sema.bindings.identifierSymbols[receiver],
               let symbol = sema.symbols.symbol(symbolID),
               symbol.kind == .class || symbol.kind == .interface || symbol.kind == .enumClass,
               case .classType = sema.types.kind(of: inferredReceiverType)
            {
                unboundClassType = inferredReceiverType
                if symbol.fqName == [interner.intern("kotlin"), symbol.name],
                   let primitive = driver.builtinTypeNamesCache.primitiveType(for: symbol.name)
                {
                    unboundClassType = sema.types.make(.primitive(primitive, .nonNull))
                }
            }
            receiverType = inferredReceiverType
        } else {
            receiverType = nil
        }

        let effectiveReceiverType = unboundClassType ?? receiverType

        // BUG-164: callable references must also support SAM-conversion to a
        // functional interface expected type, the same way lambda literals do.
        // Computed before candidate collection: the extension-vs-companion
        // preference below already needs the expected function shape.
        let expectedFunctionType: TypeID?
        let samInterfaceType: TypeID?
        if let expectedType {
            if case .functionType = sema.types.kind(of: expectedType) {
                expectedFunctionType = expectedType
                samInterfaceType = nil
            } else if let functionType = sema.types.nominalFunctionType(for: expectedType) {
                expectedFunctionType = sema.types.make(.functionType(functionType))
                samInterfaceType = nil
            } else if let samFT = driver.helpers.samFunctionType(for: expectedType, sema: sema) {
                expectedFunctionType = sema.types.make(.functionType(samFT))
                samInterfaceType = expectedType
            } else {
                expectedFunctionType = nil
                samInterfaceType = nil
            }
        } else {
            expectedFunctionType = nil
            samInterfaceType = nil
        }

        let canAdaptSam = isSamConversionArgument || ctx.callArgumentExprBeingInferred == id
        let expectedSamInterfaceType = canAdaptSam ? samInterfaceType : nil
        let expectedType = samInterfaceType == nil || canAdaptSam ? expectedType : nil

        var candidates: [SymbolID] = []
        // Resolve receiver members before the bare-property shortcut below:
        // a package `val flush` must not hide `Writer.flush` for `::flush` in
        // implicit-receiver scope. Local declarations retain lexical priority.
        let hasLocalDeclaration = locals[member] != nil
        var implicitBoundReceiver: (type: TypeID, symbol: SymbolID?)?
        var implicitPropertyCandidate: SymbolID?
        var implicitPropertyType: TypeID?
        let implicitMemberCandidates: [SymbolID] = {
            guard receiver == nil, !hasLocalDeclaration
            else { return [] }
            var receivers = ctx.implicitReceiverMemberLookupEntries()
            if let type = ctx.implicitReceiverType,
               let symbol = locals[interner.intern("this")]?.symbol,
               let index = receivers.firstIndex(where: { $0.type == type })
            {
                receivers[index].symbol = symbol
            }
            for index in receivers.indices where receivers[index].symbol == nil {
                guard let symbol = driver.helpers.nominalSymbol(
                    of: receivers[index].type,
                    types: sema.types
                ),
                let kind = sema.symbols.symbol(symbol)?.kind,
                kind == .class || kind == .enumClass
                else {
                    continue
                }
                receivers[index].symbol = symbol
            }
            var hiddenDslMarkers = Set<String>()
            for implicitReceiver in receivers {
                let markers = ctx.collectDslMarkerAnnotations(for: implicitReceiver.type)
                let isHidden = !hiddenDslMarkers.isDisjoint(with: markers)
                hiddenDslMarkers.formUnion(markers)
                if isHidden { continue }
                let nonNullImplicitReceiver = sema.types.makeNonNullable(implicitReceiver.type)
                let members = driver.helpers.collectMemberFunctionCandidates(
                    named: member,
                    receiverType: nonNullImplicitReceiver,
                    sema: sema,
                    interner: interner
                ).filter { candidate in
                    !driver.helpers.declaresExtensionReceiver(
                        candidate,
                        sema: sema,
                        interner: interner
                    ) || sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
                }
                let implicitExtensionCandidates = ctx.cachedScopeLookup(member).filter { symbolID in
                    let owner = sema.symbols.parentSymbol(for: symbolID).flatMap { ctx.cachedSymbol($0) }
                    guard let symbol = ctx.cachedSymbol(symbolID),
                          symbol.kind == .function,
                          owner == nil || owner?.kind == .package
                              || Array(symbol.fqName.dropLast()) != owner?.fqName,
                          let signature = sema.symbols.functionSignature(for: symbolID),
                          let declaredReceiver = signature.receiverType,
                          driver.helpers.declaresExtensionReceiver(
                              symbolID,
                              sema: sema,
                              interner: interner
                          )
                    else { return false }
                    return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                        callSiteReceiver: nonNullImplicitReceiver,
                        declaredReceiver: declaredReceiver,
                        sema: sema
                    )
                }
                let visibleMembers = ctx.filterByVisibility(members).0
                if !visibleMembers.isEmpty {
                    implicitBoundReceiver = implicitReceiver
                    return visibleMembers
                }
                let memberProperty = driver.helpers.lookupMemberProperty(
                    named: member,
                    receiverType: nonNullImplicitReceiver,
                    sema: sema, lexicalContext: ctx
                ).flatMap { property in
                    sema.symbols.extensionPropertyReceiverType(for: property.symbol) == nil
                        ? property
                        : nil
                }
                let memberProperties = memberProperty.map { [$0.symbol] } ?? []
                let extensionProperties = ctx.cachedScopeLookup(member).filter { symbolID in
                    let ownerKind = sema.symbols.parentSymbol(for: symbolID).flatMap { ctx.cachedSymbol($0)?.kind }
                    guard ctx.cachedSymbol(symbolID)?.kind == .property,
                          let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: symbolID),
                          ownerKind == nil || ownerKind == .package
                    else { return false }
                    return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                        callSiteReceiver: nonNullImplicitReceiver,
                        declaredReceiver: declaredReceiver,
                        sema: sema
                    )
                }
                if let property = ctx.filterByVisibility(memberProperties).0.first {
                    implicitBoundReceiver = implicitReceiver
                    implicitPropertyCandidate = property
                    implicitPropertyType = memberProperty?.type
                    return []
                }
                if let (_, implicitReceiverSymbol) = resolveClassTypeSymbol(
                    nonNullImplicitReceiver, sema: sema
                ) {
                    let enumEntryMembers = ctx.cachedScopeLookup(member).filter { symbolID in
                        guard let symbol = ctx.cachedSymbol(symbolID),
                              let ownerID = sema.symbols.parentSymbol(for: symbolID),
                              let owner = ctx.cachedSymbol(ownerID),
                              sema.symbols.enumOwnerSymbol(for: owner) == implicitReceiverSymbol.id
                        else {
                            return false
                        }
                        switch symbol.kind {
                        case .function:
                            guard let declaredReceiver = sema.symbols.functionSignature(
                                for: symbolID
                            )?.receiverType else {
                                return false
                            }
                            return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                                callSiteReceiver: nonNullImplicitReceiver,
                                declaredReceiver: declaredReceiver,
                                sema: sema
                            )
                        case .property:
                            return sema.symbols.extensionPropertyReceiverType(for: symbolID) == nil
                        default:
                            return false
                        }
                    }
                    let (enumEntryFunctions, enumEntryProperties) = enumEntryMembers.reduce(
                        into: ([SymbolID](), [SymbolID]())
                    ) { buckets, symbolID in
                        switch ctx.cachedSymbol(symbolID)?.kind {
                        case .function: buckets.0.append(symbolID)
                        case .property: buckets.1.append(symbolID)
                        default: break
                        }
                    }
                    let visibleEnumEntryMembers = ctx.filterByVisibility(enumEntryFunctions).0
                    if !visibleEnumEntryMembers.isEmpty {
                        implicitBoundReceiver = implicitReceiver
                        return visibleEnumEntryMembers
                    }
                    if let property = ctx.filterByVisibility(enumEntryProperties).0.first {
                        implicitBoundReceiver = implicitReceiver
                        implicitPropertyCandidate = property
                        implicitPropertyType = sema.symbols.propertyType(for: property)
                        return []
                    }
                }
                let visibleExtensions = ctx.filterByVisibility(implicitExtensionCandidates).0
                if !visibleExtensions.isEmpty {
                    implicitBoundReceiver = implicitReceiver
                    return visibleExtensions
                }
                if let property = ctx.filterByVisibility(extensionProperties).0.first {
                    implicitBoundReceiver = implicitReceiver
                    implicitPropertyCandidate = property
                    return []
                }
            }
            return []
        }()
        if let property = implicitPropertyCandidate, let implicitBoundReceiver {
            sema.bindings.markImplicitReceiverMember(
                id,
                name: member,
                receiverType: implicitBoundReceiver.type
            )
            if let symbol = implicitBoundReceiver.symbol {
                sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: symbol)
            }
            // A bare extension property reference inside a receiver scope
            // captures that receiver just like an explicit bound reference.
            // Specialize the selected getter with its actual type, retaining
            // the existing fallback for nominal or unresolved property types.
            let resolution = sema.symbols.extensionPropertyReceiverType(for: property).flatMap { _ in
                sema.symbols.propertyType(for: property).flatMap { propertyType in
                    resolveExtensionPropertyReferenceType(
                        property,
                        receiverType: implicitBoundReceiver.type,
                        fallbackPropertyType: propertyType,
                        sema: sema,
                        interner: interner
                    )
                }
            }
            let result = bindPropertyCallableRef(
                id,
                propertySymbol: property,
                ownerType: nil,
                expectedType: expectedType,
                range: range,
                ctx: ctx,
                resolvedPropertyType: resolution?.valueType ?? implicitPropertyType
            )
            bindExtensionPropertyGetterSpecialization(
                id, propertySymbol: property,
                specialization: resolution?.specialization, range: range, ctx: ctx
            )
            return result
        }
        // A constructor signature's `receiverType` field carries the class type
        // for the constructor body's own implicit `this`
        // (MemberHeaderCollection.swift), not a real extension-style receiver --
        // `callableFunctionType` must therefore treat it as already "bound" for
        // ordinary constructors (excluded from the resulting function type's
        // parameter list) the same way a bound `obj::method` reference is, or
        // `(Int) -> Foo` would gain a spurious leading `Foo` parameter. An inner
        // constructor is the exception for a type receiver: its enclosing
        // instance is the unbound first parameter. A value receiver binds that
        // enclosing instance.
        var isConstructorReference = false
        var unboundInnerConstructorReceiverType: TypeID?
        var isImplicitlyBoundMember = false
        var hasExplicitMemberCandidates = false
        var companionCallableReferenceReceiverType: TypeID?
        var propertyReferenceCandidate: (symbol: SymbolID, ownerType: TypeID?, type: TypeID)?
        if let effectiveReceiverType {
            let nonNullReceiver = sema.types.makeNonNullable(effectiveReceiverType)
            let memberLookupReceiver: TypeID
            if member == interner.intern("invoke"),
               case let .functionType(functionType) = sema.types.kind(of: nonNullReceiver),
               !functionType.isCallableReference,
               functionType.contextReceivers.isEmpty
            {
                let inputTypes = (functionType.receiver.map { [$0] } ?? []) + functionType.params
                let arity = inputTypes.count
                let interfaceSymbols = functionType.isSuspend
                    ? sema.types.suspendFunctionNInterfaceSymbols
                    : sema.types.functionNInterfaceSymbols
                if let interfaceSymbol = interfaceSymbols[arity] {
                    memberLookupReceiver = sema.types.make(.classType(ClassType(
                        classSymbol: interfaceSymbol,
                        args: inputTypes.map(TypeArg.in) + [.out(functionType.returnType)],
                        nullability: .nonNull
                    )))
                } else {
                    memberLookupReceiver = nonNullReceiver
                }
            } else {
                memberLookupReceiver = nonNullReceiver
            }
            let memberCandidates = driver.helpers.collectMemberFunctionCandidates(
                named: member,
                receiverType: memberLookupReceiver,
                sema: sema,
                includeUnattachedPackageExtensions: true,
                interner: interner
            ).filter { candidate in
                !driver.helpers.declaresExtensionReceiver(
                    candidate,
                    sema: sema,
                    interner: interner
                )
            }
            let enumCompanionValueOf = memberCandidates.isEmpty
                ? enumCompanionValueOfCallableReference(
                    named: member,
                    receiverType: nonNullReceiver,
                    isUnboundTypeReceiver: unboundClassType != nil,
                    ctx: ctx
                )
                : nil
            let companionCallableReference = memberCandidates.isEmpty
                ? (enumCompanionValueOf ?? companionMemberCallableReference(
                    named: member,
                    receiverType: nonNullReceiver,
                    isUnboundTypeReceiver: unboundClassType != nil,
                    ctx: ctx
                ))
                : nil
            let memberProperty = driver.helpers.lookupMemberProperty(
                named: member,
                receiverType: nonNullReceiver,
                sema: sema, lexicalContext: ctx
            ) ?? {
                guard let receiver,
                      case .thisRef = ast.arena.expr(receiver),
                      let (_, receiverSymbol) = resolveClassTypeSymbol(
                          nonNullReceiver, sema: sema
                      )
                else {
                    return nil
                }
                return ctx.cachedScopeLookup(member).compactMap { symbolID -> (symbol: SymbolID, type: TypeID)? in
                    guard let symbol = ctx.cachedSymbol(symbolID),
                          symbol.kind == .property,
                          let ownerID = sema.symbols.parentSymbol(for: symbolID),
                          let owner = ctx.cachedSymbol(ownerID),
                          sema.symbols.enumOwnerSymbol(for: owner) == receiverSymbol.id,
                          sema.symbols.extensionPropertyReceiverType(for: symbolID) == nil,
                          let propertyType = sema.symbols.propertyType(for: symbolID)
                    else {
                        return nil
                    }
                    return (symbolID, propertyType)
                }.first
            }()
            let companionMemberProperty: (symbol: SymbolID, type: TypeID)? = {
                guard unboundClassType != nil,
                      let (_, ownerSymbol) = resolveClassTypeSymbol(nonNullReceiver, sema: sema)
                else {
                    return nil
                }
                let companionSymbol = sema.symbols.companionBlockObjectSymbol(
                    for: ownerSymbol.id,
                    interner: interner
                ) ?? sema.symbols.companionObjectSymbol(for: ownerSymbol.id)
                    ?? sema.symbols.actualSymbol(for: ownerSymbol.id).flatMap {
                        sema.symbols.companionBlockObjectSymbol(for: $0, interner: interner)
                            ?? sema.symbols.companionObjectSymbol(for: $0)
                    }
                guard let companionSymbol else { return nil }
                let companionType = sema.symbols.propertyType(for: companionSymbol)
                    ?? sema.types.make(.classType(ClassType(
                        classSymbol: companionSymbol,
                        args: [],
                        nullability: .nonNull
                    )))
                guard let property = driver.helpers.lookupMemberProperty(
                    named: member,
                    receiverType: companionType,
                    sema: sema
                ), sema.symbols.extensionPropertyReceiverType(for: property.symbol) == nil
                else {
                    return nil
                }
                return property
            }()
            func isApplicableExtensionReferenceCandidate(_ symbolID: SymbolID) -> Bool {
                guard let (signature, declaredReceiver) = self.eligibleExtensionReferenceSignature(
                    symbolID, ctx: ctx, sema: sema, interner: interner
                ) else { return false }
                let receiverMatches = driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: effectiveReceiverType,
                    declaredReceiver: declaredReceiver,
                    sema: sema
                )
                if !receiverMatches {
                    guard driver.helpers.nullableGenericCallableReferenceReceiver(
                        actual: effectiveReceiverType, signature: signature,
                        targetSymbol: symbolID, interner: interner, sema: sema
                    ) != nil,
                          driver.helpers.contextualCallableReferenceBinding(
                              for: signature,
                              targetSymbol: symbolID,
                              bindReceiver: unboundClassType == nil,
                              boundReceiver: unboundClassType == nil ? (symbolID, effectiveReceiverType) : nil,
                              unboundReceiverType: unboundClassType,
                              expectedFunctionType: nil,
                              interner: interner,
                              availableContextReceiverTypes: availableContextReceiverTypes,
                              sema: sema
                          ) != nil
                    else { return false }
                }
                return receiverSatisfiesOwnTypeParameterBounds(
                    declaredReceiver: declaredReceiver,
                    signature: signature
                )
            }
            func receiverSatisfiesOwnTypeParameterBounds(
                declaredReceiver: TypeID,
                signature: FunctionSignature
            ) -> Bool {
                guard case let .typeParam(receiverParam) = sema.types.kind(
                    of: sema.types.makeNonNullable(declaredReceiver)
                ),
                    let index = signature.typeParameterSymbols.firstIndex(of: receiverParam.symbol)
                else {
                    return true
                }
                let declaredBounds = index < signature.typeParameterUpperBoundsList.count
                    ? signature.typeParameterUpperBoundsList[index] : []
                let storedBounds = sema.symbols.typeParameterUpperBounds(for: receiverParam.symbol)
                let ownParameters = signature.typeParameterSymbols
                for bound in declaredBounds + storedBounds.filter({ !declaredBounds.contains($0) }) {
                    let nonNullBound = sema.types.makeNonNullable(bound)
                    let mentionsOwnParameter = ownParameters.contains { parameter in
                        sema.types.typeContainsTypeParam(nonNullBound, symbol: parameter)
                    }
                    if !mentionsOwnParameter {
                        if !sema.types.isSubtype(nonNullReceiver, nonNullBound) { return false }
                        continue
                    }
                    if case let .classType(boundClass) = sema.types.kind(of: nonNullBound),
                       case let .classType(receiverClass) = sema.types.kind(of: nonNullReceiver),
                       !sema.types.isNominalSubtypeSymbol(receiverClass.classSymbol, of: boundClass.classSymbol)
                    {
                        return false
                    }
                }
                return true
            }
            func applicableExtensionReferenceCandidates() -> [SymbolID] {
                let nearest = lookupExtensionReferenceCandidates(
                    named: member, ctx: ctx, localSymbol: { locals[member]?.symbol },
                    matching: isApplicableExtensionReferenceCandidate
                )
                // An overload tier is applicable only if one of its candidates
                // also fits the expected callable reference type.
                guard let expectedFunctionType, !nearest.isEmpty,
                      functionInferenceParameters.isEmpty
                else { return nearest }
                func hasUninferredReturn(_ symbol: SymbolID) -> Bool {
                    driver.inferredReturnFunctions[symbol] != nil
                        && !driver.checkedInferredReturnFunctions.contains(symbol)
                }
                guard !nearest.contains(where: hasUninferredReturn) else { return nearest }
                func matchesExpectedType(_ symbol: SymbolID) -> Bool {
                    guard isApplicableExtensionReferenceCandidate(symbol),
                          !hasUninferredReturn(symbol),
                          let signature = sema.symbols.functionSignature(for: symbol)
                    else { return false }
                    return driver.helpers.contextualCallableReferenceBinding(
                        for: signature,
                        targetSymbol: symbol,
                        bindReceiver: unboundClassType == nil,
                        boundReceiver: unboundClassType == nil ? (symbol, effectiveReceiverType) : nil,
                        unboundReceiverType: unboundClassType,
                        expectedFunctionType: expectedFunctionType,
                        interner: interner,
                        availableContextReceiverTypes: availableContextReceiverTypes,
                        sema: sema
                    ) != nil
                }
                guard !nearest.contains(where: matchesExpectedType) else { return nearest }
                let contextual = lookupExtensionReferenceCandidates(
                    named: member, ctx: ctx, localSymbol: { locals[member]?.symbol },
                    matching: matchesExpectedType
                )
                return contextual.isEmpty ? nearest : contextual
            }
            if !memberCandidates.isEmpty {
                candidates = memberCandidates
                hasExplicitMemberCandidates = true
                if unboundClassType != nil,
                   let memberProperty,
                   sema.symbols.extensionPropertyReceiverType(for: memberProperty.symbol) == nil
                {
                    propertyReferenceCandidate = (
                        memberProperty.symbol,
                        nonNullReceiver,
                        memberProperty.type
                    )
                } else if let companionMemberProperty {
                    propertyReferenceCandidate = (
                        companionMemberProperty.symbol,
                        nil,
                        companionMemberProperty.type
                    )
                }
            } else if let companionCallableReference {
                // KUU-3674 (Kotlin 1.4 rule, exercised by JetBrains
                // referenceToCompanionMember.kt): `Type::name` prefers an
                // applicable package-level extension over a companion-object
                // member. Companion members reachable through the class name
                // rank *below* extensions — only a member declared on the
                // class itself would outrank them (handled above). The bound
                // companion shape still wins when an expected function type
                // rules every extension out: `() -> String` selects the bound
                // companion `foo`, while `(B) -> String` selects `fun B.foo()`.
                let extensionCandidates = applicableExtensionReferenceCandidates()
                let fittingExtensions: [SymbolID]
                if let expectedFunctionType {
                    let postponedReturnParameter = driver.helpers
                        .postponedCallableReferenceReturnTypeParameter(
                            expectedFunctionType,
                            inferenceParameters: functionInferenceParameters,
                            sema: sema
                        )
                    fittingExtensions = extensionCandidates.filter { candidate in
                        guard let signature = sema.symbols.functionSignature(for: candidate)
                        else {
                            return false
                        }
                        return driver.helpers.contextualCallableReferenceBinding(
                            for: signature,
                            targetSymbol: candidate,
                            bindReceiver: false,
                            unboundReceiverType: unboundClassType,
                            expectedFunctionType: expectedFunctionType,
                            postponedReturnTypeParameter: postponedReturnParameter,
                            interner: interner,
                            availableContextReceiverTypes: availableContextReceiverTypes,
                            sema: sema
                        ) != nil
                    }
                } else {
                    fittingExtensions = extensionCandidates
                }
                if !fittingExtensions.isEmpty {
                    candidates = fittingExtensions
                } else {
                    candidates = companionCallableReference.candidates
                    companionCallableReferenceReceiverType = companionCallableReference.receiverType
                    if let property = companionMemberProperty {
                        propertyReferenceCandidate = (
                            property.symbol,
                            nil,
                            property.type
                        )
                    }
                }
            } else {
                if let property = memberProperty,
                   sema.symbols.extensionPropertyReceiverType(for: property.symbol) == nil
                {
                    if let unboundClassType,
                       let expectedType,
                       let companionType = classNameCompanionCallableReferenceReceiverType(
                           for: unboundClassType, ctx: ctx
                       ),
                       sema.types.isSubtype(companionType, unboundClassType)
                    {
                        if prefersBoundPropertyReferenceShape(
                            propertySymbol: property.symbol,
                            ownerType: nonNullReceiver,
                            unboundValueType: property.type,
                            boundValueType: property.type,
                            expectedType: expectedType,
                            ctx: ctx
                        ) {
                            return bindPropertyCallableRef(
                                id,
                                propertySymbol: property.symbol,
                                ownerType: nil,
                                expectedType: expectedType,
                                range: range,
                                ctx: ctx,
                                resolvedPropertyType: property.type
                            )
                        }
                    }
                    return bindPropertyCallableRef(
                        id,
                        propertySymbol: property.symbol,
                        ownerType: unboundClassType != nil ? nonNullReceiver : nil,
                        expectedType: expectedType,
                        range: range,
                        ctx: ctx,
                        resolvedPropertyType: property.type
                    )
                }
                if let property = companionMemberProperty {
                    return bindPropertyCallableRef(
                        id,
                        propertySymbol: property.symbol,
                        ownerType: nil,
                        expectedType: expectedType,
                        range: range,
                        ctx: ctx,
                        resolvedPropertyType: property.type
                    )
                }
                // REFL-EXTPROP: a package-level extension property (e.g. `val
                // String.length: Int` in Stdlib/kotlin/String.kt) is registered
                // under its *declaring package's* FQ name, not under its
                // receiver class's FQ name the way an extension *function*
                // gets an alias for (HeaderCollection.swift's `.propertyDecl`
                // branch never creates the member-FQ alias its `.funDecl`
                // sibling does at KSP-443) -- so the FQ-based lookup above
                // never finds `String::length`. Match it the same way
                // `resolveExtensionPropertyGetter` resolves a plain
                // `receiver.length` read: scan scope-visible `.property`
                // symbols for one whose recorded extension receiver type
                // accepts the actual receiver type, including nullability.
                if candidates.isEmpty, unboundClassType != nil {
                    let companionExtensions = driver.callChecker.companionExtensionFunctionCandidates(
                        named: member,
                        ownerReceiverType: nonNullReceiver,
                        ctx: ctx
                    )
                    if !companionExtensions.isEmpty {
                        candidates = companionExtensions
                        companionCallableReferenceReceiverType = nonNullReceiver
                    }
                }
                if candidates.isEmpty {
                    // Only an applicable receiver can stop the lexical
                    // tier walk for an explicit property reference.
                    func receiverApplicableProperty(_ symbolID: SymbolID) -> Bool {
                        guard let symbol = ctx.cachedSymbol(symbolID),
                              symbol.kind == .property,
                              let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: symbolID),
                              !driver.callChecker.isCompanionExtension(symbolID, ctx: ctx)
                        else {
                            return false
                        }
                        return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                            callSiteReceiver: effectiveReceiverType,
                            declaredReceiver: declaredReceiver,
                            sema: sema
                        )
                    }
                    var extensionPropertyCandidates = ctx.cachedScopeLookup(member, matching: receiverApplicableProperty)
                    let companionExtensionProperty = unboundClassType == nil ? nil : ctx.cachedScopeLookup(member).first { symbolID in
                        guard let symbol = ctx.cachedSymbol(symbolID),
                              symbol.kind == .property,
                              driver.callChecker.isCompanionExtension(symbolID, ctx: ctx),
                              let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: symbolID)
                        else {
                            return false
                        }
                        return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                            callSiteReceiver: effectiveReceiverType,
                            declaredReceiver: declaredReceiver,
                            sema: sema
                        )
                    }
                    if let companionExtensionProperty,
                       let propertyType = sema.symbols.propertyType(for: companionExtensionProperty),
                       let resolution = resolveExtensionPropertyReferenceType(
                           companionExtensionProperty,
                           receiverType: nonNullReceiver,
                           fallbackPropertyType: propertyType,
                           sema: sema,
                           interner: interner
                       )
                    {
                        let resultType = bindPropertyCallableRef(
                            id,
                            propertySymbol: companionExtensionProperty,
                            ownerType: nil,
                            expectedType: expectedType,
                            range: range,
                            ctx: ctx,
                            resolvedPropertyType: resolution.valueType
                        )
                        bindExtensionPropertyGetterSpecialization(
                            id, propertySymbol: companionExtensionProperty,
                            specialization: resolution.specialization, range: range, ctx: ctx
                        )
                        return resultType
                    }
                    if let selection = contextualExtensionPropertyReferenceSelection(
                        nearest: extensionPropertyCandidates, matchingReceiver: receiverApplicableProperty,
                        member: member, receiverType: effectiveReceiverType, ownerType: unboundClassType,
                        expectedType: expectedType, expectedFunctionType: expectedFunctionType,
                        expectedSamInterfaceType: expectedSamInterfaceType,
                        isSamConversionArgument: isSamConversionArgument, range: range, ctx: ctx
                    ) {
                        switch selection {
                        case let .selected(property):
                            extensionPropertyCandidates = [property]
                        case let .ambiguous(diagnostic):
                            sema.diagnostics.emit(diagnostic)
                            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
                        }
                    }
                    var extensionPropertyReference: (
                        symbol: SymbolID,
                        valueType: TypeID,
                        specialization: ContextualCallableReferenceBinding?
                    )?
                    for propertySymbol in extensionPropertyCandidates {
                        guard let propertyType = sema.symbols.propertyType(for: propertySymbol) else {
                            continue
                        }
                        guard let resolution = resolveExtensionPropertyReferenceType(
                            propertySymbol,
                            receiverType: effectiveReceiverType,
                            fallbackPropertyType: propertyType,
                            sema: sema,
                            interner: interner
                        ) else {
                            continue
                        }
                        extensionPropertyReference = (
                            propertySymbol, resolution.valueType, resolution.specialization
                        )
                        break
                    }
                    if let extensionPropertyReference {
                        if let getter = sema.symbols.extensionPropertyGetterAccessor(
                            for: extensionPropertyReference.symbol
                        ), let signature = sema.symbols.functionSignature(for: getter),
                           !signature.contextParameterTypes.isEmpty || !signature.contextReceiverTypes.isEmpty
                        {
                            ctx.sema.diagnostics.error(
                                "KSWIFTK-SEMA-0105",
                                "Callable references to properties with context parameters are unsupported.",
                                range: range
                            )
                            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
                        }
                        if let unboundClassType,
                           let expectedType,
                           let companionType = classNameCompanionCallableReferenceReceiverType(
                               for: unboundClassType, ctx: ctx
                           ),
                           sema.types.isSubtype(companionType, unboundClassType),
                           let propertyType = sema.symbols.propertyType(
                               for: extensionPropertyReference.symbol
                           )
                        {
                            let boundResolution = resolveExtensionPropertyReferenceType(
                                extensionPropertyReference.symbol,
                                receiverType: companionType,
                                fallbackPropertyType: propertyType,
                                sema: sema,
                                interner: interner
                            )
                            let boundValueType = boundResolution?.valueType ?? propertyType
                            if prefersBoundPropertyReferenceShape(
                                propertySymbol: extensionPropertyReference.symbol,
                                ownerType: effectiveReceiverType,
                                unboundValueType: extensionPropertyReference.valueType,
                                boundValueType: boundValueType,
                                expectedType: expectedType,
                                ctx: ctx
                            ) {
                                let resultType = bindPropertyCallableRef(
                                    id,
                                    propertySymbol: extensionPropertyReference.symbol,
                                    ownerType: nil,
                                    expectedType: expectedType,
                                    range: range,
                                    ctx: ctx,
                                    resolvedPropertyType: boundValueType
                                )
                                bindExtensionPropertyGetterSpecialization(
                                    id, propertySymbol: extensionPropertyReference.symbol,
                                    specialization: boundResolution?.specialization, range: range, ctx: ctx
                                )
                                return resultType
                            }
                        }
                        let resultType = bindPropertyCallableRef(
                            id,
                            propertySymbol: extensionPropertyReference.symbol,
                            ownerType: unboundClassType != nil ? effectiveReceiverType : nil,
                            expectedType: expectedType,
                            range: range,
                            ctx: ctx,
                            resolvedPropertyType: extensionPropertyReference.valueType
                        )
                        bindExtensionPropertyGetterSpecialization(
                            id, propertySymbol: extensionPropertyReference.symbol,
                            specialization: extensionPropertyReference.specialization, range: range, ctx: ctx
                        )
                        return resultType
                    }
                    if let unboundClassType,
                       let companionType = classNameCompanionCallableReferenceReceiverType(
                           for: unboundClassType, ctx: ctx
                       )
                    {
                        let boundExtensionProperties = ctx.cachedScopeLookup(member).filter { symbolID in
                            guard let symbol = ctx.cachedSymbol(symbolID),
                                  symbol.kind == .property,
                                  let declaredReceiver = sema.symbols.extensionPropertyReceiverType(
                                      for: symbolID
                                  ),
                                  !driver.callChecker.isCompanionExtension(symbolID, ctx: ctx)
                            else {
                                return false
                            }
                            return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                                callSiteReceiver: companionType,
                                declaredReceiver: declaredReceiver,
                                sema: sema
                            )
                        }
                        for boundProperty in boundExtensionProperties {
                            guard let propertyType = sema.symbols.propertyType(for: boundProperty)
                            else {
                                continue
                            }
                            let boundResolution = resolveExtensionPropertyReferenceType(
                                boundProperty,
                                receiverType: companionType,
                                fallbackPropertyType: propertyType,
                                sema: sema,
                                interner: interner
                            )
                            let boundValueType = boundResolution?.valueType ?? propertyType
                            let boundShape = kPropertyReferenceType(
                                ownerType: nil,
                                valueType: boundValueType,
                                isMutable: isPropertySetterAccessible(boundProperty, ctx: ctx),
                                sema: sema,
                                interner: interner
                            ) ?? boundValueType
                            if let expectedType,
                               !sema.types.isSubtype(boundShape, expectedType)
                            {
                                continue
                            }
                            let resultType = bindPropertyCallableRef(
                                id,
                                propertySymbol: boundProperty,
                                ownerType: nil,
                                expectedType: expectedType,
                                range: range,
                                ctx: ctx,
                                resolvedPropertyType: boundValueType
                            )
                            bindExtensionPropertyGetterSpecialization(
                                id, propertySymbol: boundProperty,
                                specialization: boundResolution?.specialization, range: range, ctx: ctx
                            )
                            return resultType
                        }
                    }

                }
                candidates = applicableExtensionReferenceCandidates()
                if candidates.isEmpty,
                   unboundClassType != nil,
                   let (_, owner) = resolveClassTypeSymbol(nonNullReceiver, sema: sema)
                {
                    let nestedClasses = sema.symbols.lookupAll(fqName: owner.fqName + [member])
                    let nestedClass = nestedClasses
                        .compactMap { ctx.cachedSymbol($0) }
                        .first { ($0.kind == .class || $0.kind == .enumClass) && !$0.flags.contains(.innerClass) }
                    if let nestedClass,
                       let ctorCandidates = visibleConstructorCandidates(of: nestedClass, ctx: ctx)
                    {
                        candidates = ctorCandidates
                        isConstructorReference = true
                    }
                    if candidates.isEmpty,
                       let innerClass = nestedClasses
                           .compactMap({ ctx.cachedSymbol($0) })
                           .first(where: { $0.kind == .class && $0.flags.contains(.innerClass) }),
                       !ctx.filterByVisibility([innerClass.id]).0.isEmpty,
                       let ctorCandidates = visibleConstructorCandidates(of: innerClass, ctx: ctx)
                    {
                        candidates = ctorCandidates
                        isConstructorReference = true
                        unboundInnerConstructorReceiverType = nonNullReceiver
                    }
                }
                if candidates.isEmpty, unboundClassType == nil {
                    let visibleInnerConstructors = visibleInnerConstructorCandidates(
                        named: member, receiverType: nonNullReceiver, ctx: ctx
                    )
                    if !visibleInnerConstructors.isEmpty {
                        candidates = visibleInnerConstructors
                        isConstructorReference = true
                    }
                }
            }
        } else {
            let propertyCandidates = ctx.valueScopeLookup(member) { _ in true }.matches.filter { symbolID in
                guard let symbol = ctx.cachedSymbol(symbolID) else {
                    return false
                }
                return symbol.kind == .property
                    && sema.symbols.extensionPropertyReceiverType(for: symbolID) == nil
            }
            let packagePropertyShadowedByMember = propertyCandidates.first.map { propertySymbol in
                let ownerKind = sema.symbols.parentSymbol(for: propertySymbol)
                    .flatMap { sema.symbols.symbol($0)?.kind }
                return !implicitMemberCandidates.isEmpty && (ownerKind == .package || ownerKind == nil)
            } ?? false
            if let propertySymbol = propertyCandidates.first, !packagePropertyShadowedByMember {
                let propertyType = sema.symbols.propertyType(for: propertySymbol) ?? sema.types.errorType
                let isMutable = isPropertySetterAccessible(propertySymbol, ctx: ctx)
                // KSP-496/KSP-505: a bare `::member` reference to a member
                // property of the enclosing class or singleton is implicitly
                // bound to `this`. For `.class` owners the receiver is a
                // genuine instance captured by KIR lowering
                // (LambdaLowerer.isCaptureEligibleInstanceContainerSymbol).
                // For `.object` owners (companion objects, plain `object`s)
                // there is exactly one instance ever, stored in a
                // module-level global slot rather than a captured
                // per-instance field — so KIR lowering (see
                // LambdaLowerer+PropertyReferenceLowering.swift's
                // `ensurePropertyReferenceAccessor`) reads/writes that slot
                // directly and never needs a captured receiver at all.
                //
                // `.enumClass` stays excluded (kept on the pre-existing, safe
                // fallback), even though an *enum entry* is also a singleton:
                // a property declared directly in the enum class's own body
                // (e.g. a constructor-promoted `val`) is a genuine per-entry
                // *instance* field — each entry has its own value — not
                // shared global storage the way `.object` is. Confirmed by
                // testing: treating `.enumClass` the same as `.object` here
                // made `enum class E(val v: Int) { A(1), B(2) }`'s `::v`
                // read back `0` for every entry instead of each entry's own
                // value. A property declared inside one specific *entry's*
                // own body (`A { val x = 5 }`) might be a distinct, safely
                // includable case — its owner could plausibly be that
                // entry's own synthesized subclass rather than `.enumClass`
                // itself — but this could not be verified: referencing an
                // entry with a body at all (`EnumClass.ENTRY`) hits a
                // separate, pre-existing, unrelated bug (see
                // the `enum_edge_cases.kt` entry).
                // `.interface` stays excluded here too: interface-owned
                // properties have no storage of their own (always dispatched
                // through whichever class implements them), which this
                // bare-reference path does not handle yet.
                let ownerKind = sema.symbols.parentSymbol(for: propertySymbol)
                    .flatMap { sema.symbols.symbol($0)?.kind }
                let resultType: TypeID
                if let ownerKind, ownerKind != .class, ownerKind != .object {
                    resultType = propertyType
                } else {
                    let inferredType = kPropertyReferenceType(
                        ownerType: nil,
                        valueType: propertyType,
                        isMutable: isMutable,
                        sema: sema,
                        interner: interner
                    ) ?? propertyType
                    resultType = resolvedPropertyReferenceResultType(
                        expectedType: expectedType,
                        inferredType: inferredType,
                        sema: sema,
                        interner: interner
                    )
                }
                sema.bindings.bindIdentifier(id, symbol: propertySymbol)
                sema.bindings.bindCallableRefKind(id, kind: .propertyRef)
                markPropertyReferenceSamConversionIfNeeded(
                    id,
                    expectedType: expectedType,
                    resultType: resultType,
                    sema: sema
                )
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            }
            let localFunctionCandidates = ctx.scope.lookup(member, matching: { symbolID in
                guard let symbol = ctx.cachedSymbol(symbolID),
                      symbol.flags.contains(.localFunction),
                      symbol.kind == .function,
                      let signature = sema.symbols.functionSignature(for: symbolID)
                else {
                    return false
                }
                let isAnonymous = sema.symbols.isAnonymousFunction(symbolID, interner: interner)
                return signature.receiverType == nil || isAnonymous
            })
            candidates = localFunctionCandidates.isEmpty
                ? ctx.cachedScopeLookup(member).filter { symbolID in
                    guard let symbol = ctx.cachedSymbol(symbolID) else {
                        return false
                    }
                    return symbol.kind == .constructor
                        || (symbol.kind == .function
                            && (!driver.helpers.declaresExtensionReceiver(
                                symbolID,
                                sema: sema,
                                interner: interner
                            )
                                || importedCompanionExtensionReceiverSymbol(
                                    for: symbolID,
                                    member: member,
                                    ctx: ctx
                                ) != nil))
                }
                : localFunctionCandidates
            if candidates.isEmpty,
               let local = locals[member],
               let localSymbol = ctx.cachedSymbol(local.symbol),
               localSymbol.kind == .function,
               (sema.symbols.functionSignature(for: local.symbol)?.receiverType == nil
                   || sema.symbols.isAnonymousFunction(local.symbol, interner: interner))
            {
                candidates = [local.symbol]
            }
            if candidates.isEmpty {
                var implicitReceivers = ctx.implicitReceiverMemberLookupEntries()
                if let type = ctx.implicitReceiverType,
                   let symbol = locals[interner.intern("this")]?.symbol,
                   let index = implicitReceivers.firstIndex(where: { $0.type == type })
                {
                    implicitReceivers[index].symbol = symbol
                }
                for implicitReceiver in implicitReceivers.reversed() {
                    let visibleConstructors = visibleInnerConstructorCandidates(
                        named: member, receiverType: implicitReceiver.type, ctx: ctx
                    )
                    guard !visibleConstructors.isEmpty else { continue }
                    candidates = visibleConstructors
                    isConstructorReference = true
                    isImplicitlyBoundMember = true
                    implicitBoundReceiver = implicitReceiver
                    break
                }
            }
            if candidates.isEmpty {
                let classCandidates = ctx.cachedScopeLookup(member).filter { symbolID in
                    guard let symbol = ctx.cachedSymbol(symbolID) else { return false }
                    return symbol.kind == .class || symbol.kind == .enumClass || symbol.kind == .interface
                }
                if let classSym = classCandidates.first,
                   let classSymbol = ctx.cachedSymbol(classSym)
                {
                    if classSymbol.kind == .interface, classSymbol.flags.contains(.funInterface) {
                        if let type = inferFunInterfaceConstructorCallableReference(
                            id, interfaceSymbol: classSym, expectedType: expectedType, range: range, ctx: ctx
                        ) {
                            return type
                        }
                    } else if let ctorCandidates = visibleConstructorCandidates(of: classSymbol, ctx: ctx) {
                        candidates = ctorCandidates
                        isConstructorReference = true
                    }
                }
            }
            if candidates.isEmpty {
                for aliasID in ctx.cachedScopeLookup(member) {
                    guard let aliasSymbol = ctx.cachedSymbol(aliasID),
                          aliasSymbol.kind == .typeAlias
                    else { continue }
                    let aliasTypeArgs: [TypeArg] = sema.symbols
                        .typeAliasTypeParameters(for: aliasID)
                        .map {
                            .invariant(sema.types.make(.typeParam(TypeParamType(
                                symbol: $0, nullability: .nonNull
                            ))))
                        }
                    guard let expanded = driver.helpers.expandTypeAlias(
                        aliasID,
                        typeArgs: aliasTypeArgs,
                        sema: sema,
                        visited: [],
                        depth: 0,
                        diagnostics: sema.diagnostics
                    ), case let .classType(classType) = sema.types.kind(of: expanded)
                    else { continue }
                    let ownerID = sema.symbols.actualSymbol(for: classType.classSymbol)
                        ?? classType.classSymbol
                    guard let ownerSymbol = ctx.cachedSymbol(ownerID),
                          !ownerSymbol.flags.contains(.innerClass)
                    else { continue }
                    if ownerSymbol.kind == .interface, ownerSymbol.flags.contains(.funInterface) {
                        if let type = inferFunInterfaceConstructorCallableReference(
                            id, interfaceSymbol: ownerID, expectedType: expectedType, range: range, ctx: ctx
                        ) {
                            return type
                        }
                    } else if let ctorCandidates = visibleConstructorCandidates(of: ownerSymbol, ctx: ctx) {
                        candidates = ctorCandidates
                        isConstructorReference = true
                        break
                    }
                }
            }
        }

        if candidates.isEmpty, receiver == nil {
            var implicitReceivers = ctx.implicitReceiverStack
            if let type = ctx.implicitReceiverType,
               let symbol = locals[interner.intern("this")]?.symbol,
               implicitReceivers.last?.symbol != symbol
            {
                implicitReceivers.append((type, symbol))
            }
            for implicitReceiver in implicitReceivers.reversed() {
                guard let aliasedInner = driver.helpers.collectInnerClassTypeAliasConstructorCandidates(
                    named: member,
                    receiverType: implicitReceiver.type,
                    explicitTypeArgs: [],
                    ctx: ctx,
                    interner: interner
                ) else {
                    continue
                }
                candidates = ctx.filterByVisibility(aliasedInner.candidates).visible
                if !candidates.isEmpty {
                    isConstructorReference = true
                    isImplicitlyBoundMember = true
                    implicitBoundReceiver = implicitReceiver
                    break
                }
            }
        }

        if !implicitMemberCandidates.isEmpty {
            candidates = implicitMemberCandidates
            isImplicitlyBoundMember = true
            isConstructorReference = candidates.allSatisfy { candidate in
                guard sema.symbols.symbol(candidate)?.kind == .constructor,
                      let owner = sema.symbols.parentSymbol(for: candidate)
                else {
                    return false
                }
                return sema.symbols.symbol(owner)?.flags.contains(.innerClass) == true
            }
        }

        if candidates.isEmpty,
           let unboundClassType,
           let (_, owner) = resolveClassTypeSymbol(unboundClassType, sema: sema)
        {
            let nestedClasses = sema.symbols.lookupAll(fqName: owner.fqName + [member])
            func nestedConstructors(wantsInner: Bool) -> [SymbolID]? {
                for nestedID in nestedClasses {
                    let (visibleNested, _) = ctx.filterByVisibility([nestedID])
                    guard let nested = ctx.cachedSymbol(nestedID) else { continue }
                    if wantsInner {
                        guard nested.kind == .class,
                              nested.flags.contains(.innerClass),
                              !nested.flags.contains(.abstractType)
                        else { continue }
                    } else {
                        guard (nested.kind == .class || nested.kind == .enumClass),
                              !nested.flags.contains(.abstractType),
                              !nested.flags.contains(.innerClass)
                        else { continue }
                    }
                    guard !visibleNested.isEmpty else { continue }
                    let constructors = sema.symbols.lookupAll(
                        fqName: nested.fqName + [interner.intern("<init>")]
                    )
                    let (visible, _) = ctx.filterByVisibility(constructors)
                    if !visible.isEmpty { return visible }
                }
                return nil
            }
            if let visible = nestedConstructors(wantsInner: false) {
                candidates = visible
                isConstructorReference = true
            } else if let visible = nestedConstructors(wantsInner: true) {
                candidates = visible
                isConstructorReference = true
                unboundInnerConstructorReceiverType = unboundClassType
            }
            if candidates.isEmpty,
               let aliasedInner = driver.helpers.collectInnerClassTypeAliasConstructorCandidates(
                   named: member,
                   receiverType: unboundClassType,
                   explicitTypeArgs: [],
                   ctx: ctx,
                   interner: interner
               )
            {
                candidates = ctx.filterByVisibility(aliasedInner.candidates).visible
                if !candidates.isEmpty {
                    isConstructorReference = true
                    unboundInnerConstructorReceiverType = unboundClassType
                }
            }
        }

        var importedObjectCallableReferenceReceiver: (symbol: SymbolID, type: TypeID)?
        if receiver == nil, !isImplicitlyBoundMember, !candidates.isEmpty {
            var importedObjectReceivers = driver.callChecker.importedObjectDispatchReceiverOwners(
                named: member,
                candidates: candidates,
                ctx: ctx
            )
            for candidate in candidates where importedObjectReceivers[candidate] == nil {
                if let companion = importedCompanionExtensionReceiverSymbol(
                    for: candidate,
                    member: member,
                    ctx: ctx
                ) {
                    importedObjectReceivers[candidate] = companion
                }
            }
            let receiverSymbols = Set(candidates.compactMap { importedObjectReceivers[$0] })
            if importedObjectReceivers.count == candidates.count,
               receiverSymbols.count == 1,
               let objectSymbol = receiverSymbols.first
            {
                importedObjectCallableReferenceReceiver = (
                    objectSymbol,
                    sema.types.make(.classType(ClassType(
                        classSymbol: objectSymbol,
                        args: [],
                        nullability: .nonNull
                    )))
                )
            }
        }

        var isBoundReceiver = (receiver != nil
            && (unboundClassType == nil || companionCallableReferenceReceiverType != nil))
            || (isConstructorReference && unboundInnerConstructorReceiverType == nil)
            || importedObjectCallableReferenceReceiver != nil
            || isImplicitlyBoundMember
        var unboundCallableReceiverType: TypeID?
        if let unboundInnerConstructorReceiverType {
            unboundCallableReceiverType = unboundInnerConstructorReceiverType
        } else if !isBoundReceiver, !isConstructorReference {
            unboundCallableReceiverType = unboundClassType
        } else {
            unboundCallableReceiverType = nil
        }

        let expectedCallableReferenceReturnType = expectedType.flatMap {
            driver.helpers.reflectiveCallableReferenceReturnType(from: $0, sema: sema)
        }

        let propertyReferenceCandidateType: TypeID? = if let candidate = propertyReferenceCandidate {
            kPropertyReferenceType(
                ownerType: candidate.ownerType,
                valueType: candidate.type,
                isMutable: isPropertySetterAccessible(candidate.symbol, ctx: ctx),
                sema: sema,
                interner: interner
            )
        } else {
            nil
        }
        if let candidate = propertyReferenceCandidate,
           let expectedType,
           isConcreteKPropertyReferenceShape(expectedType, sema: sema, interner: interner),
           let propertyReferenceType = propertyReferenceCandidateType,
           sema.types.isSubtype(propertyReferenceType, expectedType)
        {
            return bindPropertyCallableRef(
                id,
                propertySymbol: candidate.symbol,
                ownerType: candidate.ownerType,
                expectedType: expectedType,
                range: range,
                ctx: ctx,
                resolvedPropertyType: candidate.type
            )
        }
        if let candidate = propertyReferenceCandidate,
           let expectedFunctionType,
           !sema.types.typeContainsAnyTypeParam(expectedFunctionType),
           let propertyReferenceType = propertyReferenceCandidateType,
           sema.types.isSubtype(propertyReferenceType, expectedFunctionType),
           !candidates.contains(where: { driver.inferredReturnFunctions[$0] != nil })
        {
            let functionCandidateMatches = candidates.contains { candidate in
                guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
                return driver.helpers.contextualCallableReferenceBinding(
                    for: signature,
                    bindReceiver: false,
                    expectedFunctionType: expectedFunctionType,
                    interner: interner,
                    availableContextReceiverTypes: availableContextReceiverTypes,
                    sema: sema
                ) != nil
            }
            if !functionCandidateMatches {
                return bindPropertyCallableRef(
                    id,
                    propertySymbol: candidate.symbol,
                    ownerType: candidate.ownerType,
                    expectedType: expectedType,
                    range: range,
                    ctx: ctx,
                    resolvedPropertyType: candidate.type
                )
            }
        }

        if let unboundClassType,
           member == knownNames.toString,
           let expectedFunctionType,
           case let .functionType(expectedFT) = sema.types.kind(of: expectedFunctionType),
           expectedFT.params.count == 1,
           !candidates.contains(where: { candidate in
               guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
               return signature.parameterTypes.count == 0 && signature.receiverType != nil
           })
        {
            let receiverParam = sema.types.makeNonNullable(unboundClassType)
            let inferredType = sema.types.make(.functionType(FunctionType(
                params: [receiverParam],
                returnType: sema.types.stringType,
                isSuspend: false,
                isCallableReference: true,
                nullability: .nonNull
            )))
            let resultType: TypeID
            if sema.types.typeContainsAnyTypeParam(expectedType ?? expectedFunctionType) {
                resultType = inferredType
            } else {
                driver.emitSubtypeConstraint(
                    left: inferredType,
                    right: expectedFunctionType,
                    range: range,
                    solver: ConstraintSolver(),
                    sema: sema,
                    diagnostics: ctx.sema.diagnostics
                )
                resultType = expectedSamInterfaceType ?? expectedFunctionType
            }
            sema.bindings.bindAnyToStringCallableRef(id)
            sema.bindings.bindCallableRefKind(id, kind: .functionRef)
            sema.bindings.markUnboundCallableRef(id)
            sema.bindings.bindExprType(id, type: resultType)
            return resultType
        }

        var boundReceiverType: TypeID? = if isImplicitlyBoundMember {
            implicitBoundReceiver?.type
        } else if let importedObjectCallableReferenceReceiver {
            importedObjectCallableReferenceReceiver.type
        } else if let companionCallableReferenceReceiverType {
            companionCallableReferenceReceiverType
        } else if receiver != nil && !isConstructorReference {
            effectiveReceiverType
        } else {
            nil
        }
        if isBoundReceiver,
           let candidateReceiverType = boundReceiverType,
           let expectedFunctionType,
           let session = ctx.builderInference,
           !session.isFinalized,
           session.mentionsVariable(candidateReceiverType, types: sema.types),
           !session.mentionsVariable(expectedFunctionType, types: sema.types),
           candidates.count == 1,
           let candidate = candidates.first,
           let signature = sema.symbols.functionSignature(for: candidate),
           signature.typeParameterSymbols.count == signature.classTypeParameterCount,
           let resolvedReceiverType = inferBuilderBoundCallableReferenceReceiverType(
               signature: signature,
               targetSymbol: candidate,
               boundReceiverType: candidateReceiverType,
               expectedFunctionType: expectedFunctionType,
               range: range,
               availableContextReceiverTypes: availableContextReceiverTypes,
               ctx: ctx
           )
        {
            boundReceiverType = resolvedReceiverType
        }
        // The qualifier supplies the receiver even without an expected
        // function type. Rank equally shaped extension candidates on that
        // receiver before asking the unconstrained selector for a singleton.
        if expectedType == nil, !hasExplicitMemberCandidates,
           !isConstructorReference, !isImplicitlyBoundMember,
           companionCallableReferenceReceiverType == nil, propertyReferenceCandidate == nil,
           receiver != nil, candidates.count > 1,
           let qualifiedReceiver = unboundCallableReceiverType ?? boundReceiverType,
           let first = candidates.first,
           let firstSignature = sema.symbols.functionSignature(for: first),
           candidates.allSatisfy({ candidate in
               guard driver.helpers.declaresExtensionReceiver(candidate, sema: sema, interner: interner),
                     let signature = sema.symbols.functionSignature(for: candidate),
                     let declaredReceiver = signature.receiverType,
                     declaredReceiver == sema.types.makeNonNullable(declaredReceiver)
               else { return false }
               return signature.typeParameterSymbols.isEmpty
                   && signature.contextReceiverTypes.isEmpty
                   && signature.contextParameterTypes.isEmpty
                   && signature.parameterTypes == firstSignature.parameterTypes
                   && signature.isSuspend == firstSignature.isSuspend
                   && signature.valueParameterIsVararg == firstSignature.valueParameterIsVararg
                   && signature.valueParameterHasDefaultValues == firstSignature.valueParameterHasDefaultValues
           })
        {
            candidates = driver.callChecker.preferMostSpecificMemberReceiverCandidates(
                candidates, receiverType: qualifiedReceiver, sema: sema, interner: interner
            )
        }
        if candidates.count == 1 {
            driver.inferFunctionReturnTypesIfNeeded(for: candidates)
        } else if let expectedFunctionType,
                  case let .functionType(expectedFunction) = sema.types.kind(of: expectedFunctionType),
                  candidates.contains(where: {
                      driver.inferredReturnFunctions[$0] != nil
                          && !driver.checkedInferredReturnFunctions.contains($0)
                  })
        {
            // The inferred return is unavailable while choosing a dependency.
            // Infer only an unambiguous input shape. A broader unselected
            // overload must not introduce a dependency cycle.
            let inputType = sema.types.make(.functionType(FunctionType(
                contextReceivers: expectedFunction.contextReceivers,
                receiver: expectedFunction.receiver,
                params: expectedFunction.params,
                returnType: sema.types.nullableAnyType,
                isSuspend: expectedFunction.isSuspend,
                isCallableReference: expectedFunction.isCallableReference,
                nullability: expectedFunction.nullability,
                throws: expectedFunction.throws
            )))
            let inputMatches = candidates.filter { candidate in
                guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
                return driver.helpers.contextualCallableFunctionType(
                    for: signature,
                    targetSymbol: candidate,
                    bindReceiver: isBoundReceiver,
                    boundReceiver: boundReceiverType.map { (candidate, $0) },
                    unboundReceiverType: unboundCallableReceiverType,
                    expectedFunctionType: inputType,
                    interner: interner,
                    availableContextReceiverTypes: availableContextReceiverTypes,
                    sema: sema
                ) != nil
            }
            if inputMatches.count == 1 {
                driver.inferFunctionReturnTypesIfNeeded(for: inputMatches)
            }
        }
        // Constructor variables can be inferred from a bound member whose
        // receiver fixes every generic slot. They must not turn independent
        // generic functions into an upper-bound instantiation.
        let inferenceParameters: Set<SymbolID>
        if functionInferenceParameters.count != ctx.callableReferenceInferenceParameters.count,
           isBoundReceiver, boundReceiverType != nil, !isConstructorReference,
           candidates.count == 1, let target = candidates.first,
           let signature = sema.symbols.functionSignature(for: target),
           signature.typeParameterSymbols.count == signature.classTypeParameterCount,
           !driver.helpers.declaresExtensionReceiver(target, sema: sema, interner: interner)
        {
            inferenceParameters = ctx.callableReferenceInferenceParameters
        } else {
            inferenceParameters = functionInferenceParameters
        }
        let postponedReturnParameter = driver.helpers.postponedCallableReferenceReturnTypeParameter(
            expectedFunctionType, inferenceParameters: inferenceParameters, sema: sema
        )
        let hasUncontextualPropertyFunctionOverload = propertyReferenceCandidate != nil
            && !candidates.isEmpty
            && expectedFunctionType == nil
            && expectedCallableReferenceReturnType == nil
        var chosen: SymbolID? = if hasUncontextualPropertyFunctionOverload {
            nil
        } else {
            driver.helpers.chooseCallableReferenceTarget(
                from: candidates,
                expectedType: expectedFunctionType ?? expectedType,
                bindReceiver: isBoundReceiver,
                boundReceiverType: boundReceiverType,
                unboundReceiverType: unboundCallableReceiverType,
                expectedCallableReferenceReturnType: expectedCallableReferenceReturnType,
                postponedReturnTypeParameter: postponedReturnParameter,
                interner: interner,
                availableContextReceiverTypes: availableContextReceiverTypes,
                enclosingInferenceParameters: inferenceParameters,
                sema: sema
            )
        }
        if chosen == nil,
           let candidate = propertyReferenceCandidate,
           let expectedFunctionType,
           let propertyReferenceType = propertyReferenceCandidateType,
           sema.types.isSubtype(propertyReferenceType, expectedFunctionType)
        {
            return bindPropertyCallableRef(
                id,
                propertySymbol: candidate.symbol,
                ownerType: candidate.ownerType,
                expectedType: expectedType,
                range: range,
                ctx: ctx,
                resolvedPropertyType: candidate.type
            )
        }

        if chosen == nil,
           hasExplicitMemberCandidates,
           !isConstructorReference,
           !isImplicitlyBoundMember,
           companionCallableReferenceReceiverType == nil,
           let expectedFunctionType,
           let effectiveReceiverType
        {
            let nonNullReceiver = sema.types.makeNonNullable(effectiveReceiverType)
            func isApplicableExtension(_ symbolID: SymbolID) -> Bool {
                guard let declaredReceiver = self.eligibleExtensionReferenceSignature(
                    symbolID, ctx: ctx, sema: sema, interner: interner
                )?.declaredReceiver else { return false }
                return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: effectiveReceiverType,
                    declaredReceiver: declaredReceiver,
                    sema: sema
                )
            }
            let extensions = lookupExtensionReferenceCandidates(
                named: member, ctx: ctx, localSymbol: { locals[member]?.symbol },
                matching: isApplicableExtension
            )
            if extensions.count == 1 {
                driver.inferFunctionReturnTypesIfNeeded(for: extensions)
            }
            let matching = extensions.filter { candidate in
                guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
                return driver.helpers.contextualCallableReferenceBinding(
                    for: signature,
                    targetSymbol: candidate,
                    bindReceiver: isBoundReceiver,
                    boundReceiver: boundReceiverType.map { (candidate, $0) },
                    unboundReceiverType: unboundCallableReceiverType,
                    expectedFunctionType: expectedFunctionType,
                    postponedReturnTypeParameter: postponedReturnParameter,
                    interner: interner,
                    availableContextReceiverTypes: availableContextReceiverTypes,
                    sema: sema
                ) != nil
            }
            let mostSpecific = driver.callChecker.preferMostSpecificMemberReceiverCandidates(
                matching, receiverType: nonNullReceiver, sema: sema, interner: interner
            )
            if mostSpecific.count == 1 {
                candidates = mostSpecific
                chosen = mostSpecific[0]
            }
        }

        if chosen == nil,
           receiver != nil,
           !isBoundReceiver,
           !isConstructorReference,
           !isImplicitlyBoundMember,
           companionCallableReferenceReceiverType == nil,
           propertyReferenceCandidate == nil,
           let unboundClassType
        {
            let companionType = classNameCompanionCallableReferenceReceiverType(
                for: unboundClassType,
                ctx: ctx
            )
            let boundCompanionExtensions = driver.callChecker.companionExtensionFunctionCandidates(
                named: member,
                ownerReceiverType: sema.types.makeNonNullable(unboundClassType),
                ctx: ctx
            )
            if companionType != nil || !boundCompanionExtensions.isEmpty {
                let boundMembers = companionType.map { companionType in
                    driver.helpers.collectMemberFunctionCandidates(
                        named: member,
                        receiverType: companionType,
                        sema: sema,
                        interner: interner
                    ).filter { candidate in
                        !driver.helpers.declaresExtensionReceiver(
                            candidate,
                            sema: sema,
                            interner: interner
                        )
                    }
                } ?? []
                let boundExtensions: [SymbolID] = companionType.map { companionType in
                    func isApplicableExtension(_ symbolID: SymbolID) -> Bool {
                        guard let declaredReceiver = self.eligibleExtensionReferenceSignature(
                            symbolID, ctx: ctx, sema: sema, interner: interner
                        )?.declaredReceiver else { return false }
                        return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                            callSiteReceiver: companionType,
                            declaredReceiver: declaredReceiver,
                            sema: sema
                        )
                    }
                    return lookupExtensionReferenceCandidates(
                        named: member, ctx: ctx, localSymbol: { locals[member]?.symbol },
                        matching: isApplicableExtension
                    )
                } ?? []
                func boundCandidateReceiverType(for candidate: SymbolID) -> TypeID {
                    boundCompanionExtensions.contains(candidate)
                        ? sema.types.makeNonNullable(unboundClassType)
                        : (companionType ?? sema.types.makeNonNullable(unboundClassType))
                }
                let boundPool = boundMembers + boundExtensions + boundCompanionExtensions
                if boundPool.count == 1 {
                    driver.inferFunctionReturnTypesIfNeeded(for: boundPool)
                }
                func boundMatch(_ candidate: SymbolID) -> Bool {
                    guard let signature = sema.symbols.functionSignature(for: candidate)
                    else { return false }
                    return driver.helpers.contextualCallableReferenceBinding(
                        for: signature,
                        targetSymbol: candidate,
                        bindReceiver: true,
                        boundReceiver: (candidate, boundCandidateReceiverType(for: candidate)),
                        expectedFunctionType: expectedFunctionType,
                        postponedReturnTypeParameter: postponedReturnParameter,
                        interner: interner,
                        availableContextReceiverTypes: availableContextReceiverTypes,
                        sema: sema
                    ) != nil
                }
                let boundChosen = boundPool.filter(boundMatch)
                let mostSpecificBound = driver.callChecker.preferMostSpecificMemberReceiverCandidates(
                    boundChosen,
                    receiverType: companionType ?? sema.types.makeNonNullable(unboundClassType),
                    sema: sema, interner: interner
                )
                if mostSpecificBound.count == 1 {
                    candidates = mostSpecificBound
                    chosen = mostSpecificBound[0]
                    let boundType = boundCandidateReceiverType(for: mostSpecificBound[0])
                    companionCallableReferenceReceiverType = boundType
                    boundReceiverType = boundType
                    unboundCallableReceiverType = nil
                    isBoundReceiver = true
                }
            }
        }

        if let chosen,
           let signature = sema.symbols.functionSignature(for: chosen)
        {
            var contextualSpecialization: ContextualCallableReferenceBinding?
            var inferredType = driver.helpers.callableFunctionType(
                for: signature,
                bindReceiver: isBoundReceiver,
                boundReceiver: boundReceiverType.map { (chosen, $0) },
                unboundReceiverType: unboundCallableReceiverType,
                targetSymbol: chosen,
                interner: interner,
                sema: sema
            )
            if let expectedFunctionType,
               let unitCoercedType = driver.helpers.unitCoercedCallableReferenceType(
                   inferredType,
                   expectedFunctionType: expectedFunctionType,
                   sema: sema
               )
            {
                inferredType = unitCoercedType
            }
            let resultType: TypeID
            func resultTypePreservingSuspendConversionSource(_ fallback: TypeID) -> TypeID {
                guard expectedSamInterfaceType == nil,
                      let expectedFunctionType,
                      let convertedType = sema.types.suspendConversionType(from: inferredType, to: expectedFunctionType)
                else {
                    return fallback
                }
                return ctx.isCallableReferenceArgument ? inferredType : convertedType
            }
            func specializeExpectedReference(
                expected: TypeID,
                targetSymbol: SymbolID? = nil,
                postponedReturnTypeParameter: SymbolID? = nil
            ) -> ContextualCallableReferenceBinding? {
                self.driver.helpers.contextualCallableReferenceBinding(
                    for: signature,
                    targetSymbol: targetSymbol,
                    bindReceiver: isBoundReceiver,
                    boundReceiver: boundReceiverType.map { (chosen, $0) },
                    unboundReceiverType: unboundCallableReceiverType,
                    expectedFunctionType: expected,
                    postponedReturnTypeParameter: postponedReturnTypeParameter,
                    interner: interner,
                    availableContextReceiverTypes: availableContextReceiverTypes,
                    enclosingInferenceParameters: inferenceParameters,
                    sema: sema
                )
            }
            // An expected type that still mentions type parameters belongs to a
            // generic signature whose type arguments are inferred from this very
            // argument (`fun <T> runCatching(block: () -> T)`). Checking against
            // it would fail, and adopting it would hide the concrete type the
            // caller needs for inference, so report the reference's own type.
            if let expectedFunctionType {
                let concreteResult = expectedSamInterfaceType
                    ?? expectedType.flatMap { expected in
                        isConcreteKFunctionReferenceShape(expected, sema: sema, interner: interner)
                            ? sema.types.makeNonNullable(expected)
                            : nil
                    }
                    ?? expectedFunctionType
                if !signature.reifiedTypeParameterIndices.isEmpty {
                    if let specialization = specializeExpectedReference(
                        expected: expectedFunctionType,
                        postponedReturnTypeParameter: postponedReturnParameter
                    ) {
                        inferredType = specialization.functionType
                        contextualSpecialization = specialization
                    } else {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-INFER", "Cannot infer type arguments for reified callable reference.", range: range
                        )
                    }
                    resultType = resultTypePreservingSuspendConversionSource(
                        postponedReturnParameter == nil ? concreteResult : inferredType
                    )
                } else if let postponedReturnParameter,
                          let specialization = specializeExpectedReference(
                              expected: expectedFunctionType,
                              postponedReturnTypeParameter: postponedReturnParameter
                          ) {
                    inferredType = specialization.functionType
                    contextualSpecialization = specialization
                    resultType = inferredType
                } else if !sema.types.typeContainsAnyTypeParam(concreteResult) {
                    if let specialization = specializeExpectedReference(expected: expectedFunctionType) {
                        inferredType = specialization.functionType
                        contextualSpecialization = specialization
                    } else {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-TYPE-0001",
                            "Type constraint could not be satisfied.",
                            range: range
                        )
                    }
                    // Keep the selected reference's concrete function type.
                    // `expectedFunctionType` may be an input-only placeholder
                    // such as `(Char) -> Any?` synthesized while an overloaded
                    // call compares HOF candidates. Widening the reference to
                    // that placeholder hides its real return type from the
                    // enclosing overload resolver.
                    resultType = resultTypePreservingSuspendConversionSource(
                        expectedSamInterfaceType ?? inferredType
                    )
                } else if isConstructorReference,
                          let unboundInnerConstructorReceiverType,
                          let innerConstructorExpectedType = driver.helpers.specializeInnerConstructorExpectedFunctionType(
                              expectedFunctionType,
                              targetSymbol: chosen,
                              unboundReceiverType: unboundInnerConstructorReceiverType,
                              inferenceParameters: inferenceParameters,
                              sema: sema
                          ),
                          let specialization = specializeExpectedReference(
                              expected: innerConstructorExpectedType,
                              targetSymbol: chosen,
                              postponedReturnTypeParameter: postponedReturnParameter
                          )
                {
                    inferredType = specialization.functionType
                    contextualSpecialization = specialization
                    resultType = inferredType
                } else {
                    // A generic call may infer its input type arguments from a
                    // callable reference. A constructor reference first maps
                    // its class type parameters through the expected function
                    // type so `create(::Bypass, s)` reports `() -> Bypass<I, S>`
                    // written in the call's own variables: `Bypass<B.I, B.S>`
                    // with foreign (unsolvable) parameters would otherwise add
                    // `B.I <: T <: B.I` bounds that conflict with evidence the
                    // sibling arguments supply (KUU-3974). For other shapes,
                    // preserve the reference's concrete function type, but
                    // still bind a scalar-vararg adapter so the call resolver
                    // can infer from its expanded inputs.
                    if isConstructorReference,
                       !signature.typeParameterSymbols.isEmpty,
                       let specialization = specializeExpectedReference(
                           expected: expectedFunctionType,
                           targetSymbol: chosen,
                           postponedReturnTypeParameter: postponedReturnParameter
                       )
                    {
                        inferredType = specialization.functionType
                        contextualSpecialization = specialization
                    } else if ctx.isCallableReferenceArgument,
                              signature.valueParameterIsVararg.contains(true),
                              let specialization = specializeExpectedReference(
                                  expected: expectedFunctionType,
                                  targetSymbol: chosen,
                                  postponedReturnTypeParameter: postponedReturnParameter
                              )
                    {
                        inferredType = specialization.functionType
                        contextualSpecialization = specialization
                    } else if !signature.typeParameterSymbols.isEmpty,
                              !driver.helpers.callableReferenceExpectedTypeHasInferenceParameters(
                                  expectedFunctionType,
                                  inferenceParameters: inferenceParameters,
                                  sema: sema
                              ),
                              let specialization = specializeExpectedReference(
                                  expected: expectedFunctionType,
                                  targetSymbol: chosen,
                                  postponedReturnTypeParameter: postponedReturnParameter
                              )
                    {
                        inferredType = specialization.functionType
                        contextualSpecialization = specialization
                    }
                    resultType = inferredType
                }

            } else {
                if !signature.reifiedTypeParameterIndices.isEmpty {
                    if isBoundReceiver,
                       let specialization = driver.helpers.contextualCallableReferenceBinding(
                           for: signature, bindReceiver: true,
                           boundReceiver: boundReceiverType.map { (chosen, $0) },
                           unboundReceiverType: unboundCallableReceiverType,
                           expectedFunctionType: nil,
                           expectedCallableReferenceReturnType: expectedCallableReferenceReturnType,
                           interner: interner,
                           availableContextReceiverTypes: availableContextReceiverTypes,
                           sema: sema
                       ) {
                        inferredType = specialization.functionType
                        contextualSpecialization = specialization
                    } else {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-INFER", "Reified callable reference requires contextual type arguments.", range: range
                        )
                    }
                }
                if let expectedCallableReferenceReturnType,
                   !signature.typeParameterSymbols.isEmpty
                {
                    if let specialization = driver.helpers.contextualCallableReferenceBinding(
                        for: signature,
                        bindReceiver: isBoundReceiver,
                        boundReceiver: boundReceiverType.map { (chosen, $0) },
                        unboundReceiverType: unboundCallableReceiverType,
                        expectedFunctionType: nil,
                        expectedCallableReferenceReturnType: expectedCallableReferenceReturnType,
                        interner: interner,
                        availableContextReceiverTypes: availableContextReceiverTypes,
                        sema: sema
                    ) {
                        inferredType = specialization.functionType
                        contextualSpecialization = specialization
                    } else {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-TYPE-0001",
                            "Type constraint could not be satisfied.",
                            range: range
                        )
                    }
                }
                if contextualSpecialization == nil && signature.reifiedTypeParameterIndices.isEmpty {
                    let declaredReceiver = signature.receiverType
                    let receiverSuppliesParameters = boundReceiverType != nil && declaredReceiver != nil
                    for (index, typeParameter) in signature.typeParameterSymbols.enumerated() {
                        let requiresReceiverEvidence = !isConstructorReference
                            && index >= signature.classTypeParameterCount
                        let solvedByReceiver = requiresReceiverEvidence && receiverSuppliesParameters
                            && declaredReceiver.map {
                                sema.types.typeContainsTypeParam($0, symbol: typeParameter)
                            } == true
                        guard sema.types.typeContainsTypeParam(inferredType, symbol: typeParameter)
                            || (requiresReceiverEvidence && !solvedByReceiver)
                        else {
                            continue
                        }
                        let parameterName = (sema.symbols.symbol(typeParameter)?.name)
                            .map(interner.resolve) ?? "?"
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-INFER",
                            "Cannot infer type for type parameter '\(parameterName)'. Specify it explicitly.",
                            range: range
                        )
                    }
                }
                resultType = inferredType
            }
            if let expectedSamInterfaceType,
               resultType == expectedSamInterfaceType
            {
                sema.bindings.markSamConversion(id)
                sema.bindings.bindSamInterfaceType(id, type: expectedSamInterfaceType)
                sema.bindings.bindSamUnderlyingFunctionType(id, type: expectedFunctionType ?? inferredType)
            }
            let requiresFunctionConversion: Bool = {
                guard case let .functionType(function) = sema.types.kind(of: resultType) else { return false }
                return function.isSuspend != signature.isSuspend
                    || (function.returnType == sema.types.unitType && signature.returnType != sema.types.unitType)
            }()
            let suspendFunctionConversion = expectedFunctionType.map {
                sema.types.suspendConversionType(from: resultType, to: $0) != nil
            } ?? false
            let jvmSuspendFunctionConversion = driver.compilationContext?.options.emit.isJVM == true
                && suspendFunctionConversion
            if let expectedFunctionType,
               expectedSamInterfaceType == nil,
               callableReferenceReturnRequiresBoxing(
                   resultType: resultType,
                   expectedFunctionType: expectedFunctionType,
                   sema: sema
               ) || jvmSuspendFunctionConversion
            {
                sema.bindings.bindFunctionValueExpectedType(id, type: expectedFunctionType)
            }
            if let contextualSpecialization,
               contextualSpecialization.requiresAdapter || !contextualSpecialization.typeArguments.isEmpty
                   || requiresFunctionConversion
            {
                bindCallableReferenceBinding(
                    id, target: chosen, specialization: contextualSpecialization, range: range, ctx: ctx,
                    requiresFunctionConversion: requiresFunctionConversion,
                    dispatchReceiverSymbol: importedObjectCallableReferenceReceiver?.symbol
                )
            }
            // An imported singleton receiver must reach KIR lowering even
            // when the reference needs no signature adaptation — otherwise
            // the generated thunk calls the member without its receiver
            // (KUU-4364). JVM inline expansion also uses the binding when
            // the reference has no type arguments or adapted parameters.
            let needsJVMInlineBinding = driver.compilationContext?.options.emit.isJVM == true
                && signature.typeParameterSymbols.isEmpty
                && sema.symbols.symbol(chosen)?.flags.contains(.inlineFunction) == true
            if importedObjectCallableReferenceReceiver != nil || needsJVMInlineBinding,
               sema.bindings.callableReferenceBinding(for: id) == nil
            {
                sema.bindings.bindCallableReference(id, binding: CallBinding(
                    chosenCallee: chosen,
                    substitutedTypeArguments: [],
                    parameterMapping: [:],
                    dispatchReceiverSymbol: importedObjectCallableReferenceReceiver?.symbol
                ))
            }
            sema.bindings.bindIdentifier(id, symbol: chosen)
            sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
            sema.bindings.bindCallableRefKind(id, kind: .functionRef)
            if isImplicitlyBoundMember {
                sema.bindings.markImplicitReceiverMember(
                    id,
                    name: member,
                    receiverType: implicitBoundReceiver?.type
                )
                if let receiverSymbol = implicitBoundReceiver?.symbol {
                    sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
                }
            }
            if unboundClassType != nil,
               companionCallableReferenceReceiverType == nil,
               (!isConstructorReference || unboundInnerConstructorReceiverType != nil)
            {
                sema.bindings.markUnboundCallableRef(id)
            } else {
                // Re-inference under a different expected type may flip the
                // reference to a bound interpretation (companion member or
                // `companion fun C.member` extension). Clear the mark an
                // earlier unbound-shaped inference left so KIR lowering
                // captures the receiver (KUU-3820).
                sema.bindings.unmarkUnboundCallableRef(id)
            }
            let captures = receiver.map { recv in
                driver.captureAnalyzer.collectCapturedOuterSymbols(
                    in: recv,
                    ast: ast,
                    sema: sema,
                    outerSymbols: outerSymbols
                )
            } ?? []
            sema.bindings.bindCaptureSymbols(id, symbols: captures)
            sema.bindings.bindExprType(id, type: resultType)
            return resultType
        }

        if candidates.isEmpty {
            var privateMemberProbeTypes = effectiveReceiverType.map {
                [sema.types.makeNonNullable($0)]
            } ?? []
            if unboundClassType != nil,
               let (_, ownerSymbol) = effectiveReceiverType.flatMap({
                   resolveClassTypeSymbol($0, sema: sema)
               }),
               let companionType = driver.helpers.companionScopeType(
                   for: ownerSymbol.id, ctx: ctx
               )
            {
                privateMemberProbeTypes.append(companionType)
            }
            if let privateMember = driver.helpers.inaccessiblePrivateQualifiedMember(
                named: member,
                probeReceiverTypes: privateMemberProbeTypes,
                ctx: ctx
            ) ?? driver.helpers.inaccessiblePrivateImplicitReceiverMember(
                named: member, ctx: ctx
            ) {
                driver.helpers.emitVisibilityError(
                    for: privateMember,
                    name: interner.resolve(member),
                    range: range,
                    diagnostics: ctx.sema.diagnostics
                )
            } else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0022",
                    "Unresolved reference '::\(interner.resolve(member))'.",
                    range: range
                )
            }
        } else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-TYPE-0001",
                "No unambiguous callable reference matches the expected function type.",
                range: range
            )
        }
        let fallbackType: TypeID = if let expectedType,
                                      case .functionType = sema.types.kind(of: expectedType)
        {
            expectedType
        } else if candidates.isEmpty {
            sema.types.errorType
        } else {
            sema.types.anyType
        }
        let fallbackCaptures = receiver.map { recv in
            driver.captureAnalyzer.collectCapturedOuterSymbols(
                in: recv,
                ast: ast,
                sema: sema,
                outerSymbols: outerSymbols
            )
        } ?? []
        sema.bindings.bindCaptureSymbols(id, symbols: fallbackCaptures)
        sema.bindings.bindExprType(id, type: fallbackType)
        return fallbackType
    }

    // An alias with no written type parameters can already name a fully
    // specialized receiver. Use its resolved type rather than inferring its
    // spelling as a value. Unqualified callable receivers can also use an
    // ordinary function type; qualified classifier traversal stays nominal.
    private func zeroParameterAliasReceiverType(
        _ symbol: SemanticSymbol, ctx: TypeInferenceContext, allowFunctionType: Bool = false
    ) -> TypeID? {
        let sema = ctx.sema
        guard symbol.kind == .typeAlias,
              sema.symbols.typeAliasTypeParameters(for: symbol.id).isEmpty,
              let expanded = driver.helpers.expandTypeAlias(
                  symbol.id, typeArgs: [], sema: sema, visited: [], depth: 0
              )
        else { return nil }
        let kind = sema.types.kind(of: expanded)
        if allowFunctionType,
           case let .functionType(functionType) = kind,
           functionType.nullability == .nonNull,
           !functionType.isSuspend,
           functionType.contextReceivers.isEmpty,
           functionType.throws.isEmpty,
           !functionType.isCallableReference
        {
            return expanded
        }
        guard case let .classType(classType) = kind,
              classType.nullability == .nonNull,
              let target = ctx.cachedSymbol(classType.classSymbol),
              target.kind == .class || target.kind == .interface || target.kind == .enumClass
        else { return nil }
        return expanded
    }

    private func primitiveCallableRefReceiverName(
        _ receiver: ExprID,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> InternedString? {
        let ast = ctx.ast
        let interner = ctx.interner
        if case let .nameRef(name, _) = ast.arena.expr(receiver) {
            guard locals[name] == nil else { return nil }
            for candidateID in ctx.cachedScopeLookup(name) {
                guard let sym = ctx.cachedSymbol(candidateID) else { continue }
                if sym.kind == .typeAlias,
                   ctx.filterByVisibility([candidateID]).visible.contains(candidateID),
                   zeroParameterAliasReceiverType(sym, ctx: ctx, allowFunctionType: true) != nil
                {
                    return nil
                }
                guard sym.kind == .class || sym.kind == .interface || sym.kind == .enumClass else { continue }
                if sym.fqName != [interner.intern("kotlin"), sym.name] {
                    return nil
                }
                break
            }
            return name
        }
        let sema = ctx.sema
        guard case let .memberCall(owner, name, typeArguments, arguments, _) = ast.arena.expr(receiver),
              arguments.isEmpty, typeArguments.isEmpty,
              !ast.arena.isExplicitCall(receiver),
              driver.builtinTypeNamesCache.primitiveType(for: name) != nil,
              case let .nameRef(packageName, _) = ast.arena.expr(owner),
              packageName == interner.intern("kotlin"),
              locals[packageName] == nil
        else {
            return nil
        }
        if let implicitReceiver = ctx.implicitReceiverType,
           driver.helpers.lookupMemberProperty(
               named: packageName,
               receiverType: sema.types.makeNonNullable(implicitReceiver),
               sema: sema
           ) != nil {
            return nil
        }
        guard sema.symbols.lookupAll(fqName: [packageName]).contains(where: {
                  sema.symbols.symbol($0)?.kind == .package
              }),
              sema.symbols.lookupAll(fqName: [packageName, name]).contains(where: {
                  guard let symbol = sema.symbols.symbol($0) else { return false }
                  return symbol.kind == .class || symbol.kind == .interface || symbol.kind == .enumClass
              })
        else {
            return nil
        }
        return name
    }

    private func inferPrimitiveOperatorCallableRefExpr(
        _ id: ExprID,
        receiverName: InternedString,
        member: InternedString,
        expectedType: TypeID?,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard let primitive = driver.builtinTypeNamesCache.primitiveType(for: receiverName) else {
            return nil
        }
        let op: BinaryOp
        let knownNames = KnownCompilerNames(interner: interner)
        switch member {
        case knownNames.plus: op = .add
        case knownNames.times: op = .multiply
        case knownNames.and: op = .bitwiseAnd
        case knownNames.or: op = .bitwiseOr
        case knownNames.xor: op = .bitwiseXor
        default: return nil
        }
        let requiresExpectedType: Bool
        switch primitive {
        case .int, .long, .uint, .ulong, .float, .double:
            guard op == .add || op == .multiply else { return nil }
            requiresExpectedType = true
        case .boolean:
            guard op == .bitwiseAnd || op == .bitwiseOr || op == .bitwiseXor else { return nil }
            requiresExpectedType = false
        default:
            return nil
        }
        let contextualType = expectedType.map { type in
            sema.types.nominalFunctionType(for: type).map {
                sema.types.make(.functionType($0))
            } ?? type
        }
        if requiresExpectedType {
            guard let contextualType, case .functionType = sema.types.kind(of: contextualType) else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0003",
                    "Ambiguous overload resolution for '\(interner.resolve(receiverName))::\(interner.resolve(member))'.",
                    range: range
                )
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
        }
        let operandType = sema.types.make(.primitive(primitive, .nonNull))
        let functionType = sema.types.make(.functionType(FunctionType(
            params: [operandType, operandType],
            returnType: operandType,
            isSuspend: false,
            isCallableReference: true,
            nullability: .nonNull
        )))
        if let contextualType {
            driver.emitSubtypeConstraint(
                left: functionType,
                right: contextualType,
                range: range,
                solver: ConstraintSolver(),
                sema: sema,
                diagnostics: ctx.sema.diagnostics
            )
        }
        sema.bindings.bindPrimitiveOperatorCallableRef(id, op: op)
        sema.bindings.bindCallableRefKind(id, kind: .functionRef)
        let resultType = contextualType ?? functionType
        sema.bindings.bindExprType(id, type: resultType)
        return resultType
    }

    private func inferPrimitiveUnaryOperatorCallableRefExpr(
        _ id: ExprID,
        receiverName: InternedString,
        member: InternedString,
        expectedType: TypeID?,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard member == knownNames.not,
              let primitive = driver.builtinTypeNamesCache.primitiveType(for: receiverName)
        else {
            return nil
        }
        guard case .boolean = primitive else { return nil }

        let booleanType = sema.types.booleanType
        let functionType = sema.types.make(.functionType(FunctionType(
            params: [booleanType],
            returnType: booleanType,
            isSuspend: false,
            isCallableReference: true,
            nullability: .nonNull
        )))
        if let expectedType {
            let constraintTarget = sema.types.nominalFunctionType(for: expectedType).map {
                sema.types.make(.functionType($0))
            } ?? expectedType
            driver.emitSubtypeConstraint(
                left: functionType,
                right: constraintTarget,
                range: range,
                solver: ConstraintSolver(),
                sema: sema,
                diagnostics: ctx.sema.diagnostics
            )
        }

        sema.bindings.bindPrimitiveUnaryOperatorCallableRef(id, op: .not)
        sema.bindings.bindCallableRefKind(id, kind: .functionRef)
        let resultType = expectedType ?? functionType
        sema.bindings.bindExprType(id, type: resultType)
        return resultType
    }

    private enum ContextualPropertyReferenceSelection {
        case selected(SymbolID)
        case ambiguous(Diagnostic)
    }

    private func contextualExtensionPropertyReferenceSelection(
        nearest: [SymbolID],
        matchingReceiver: (SymbolID) -> Bool,
        member: InternedString,
        receiverType: TypeID,
        ownerType: TypeID?,
        expectedType: TypeID?,
        expectedFunctionType: TypeID?,
        expectedSamInterfaceType: TypeID?,
        isSamConversionArgument: Bool,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> ContextualPropertyReferenceSelection? {
        let sema = ctx.sema
        let interner = ctx.interner
        // Like extension function references, retain the receiver-only tier
        // until a closed contextual shape can establish applicability.
        guard let expectedType, !nearest.isEmpty,
              (expectedSamInterfaceType == nil || isSamConversionArgument),
              ctx.callableReferenceInferenceParameters.isEmpty,
              !sema.types.typeContainsAnyTypeParam(expectedType),
              expectedFunctionType != nil || isConcreteKPropertyReferenceShape(
                  expectedType, sema: sema, interner: interner
              )
        else { return nil }
        // The existing class-name/companion branch considers both bound and
        // unbound property reference shapes. Do not preempt that choice.
        if let ownerType,
           let companion = classNameCompanionCallableReferenceReceiverType(for: ownerType, ctx: ctx),
           sema.types.isSubtype(companion, ownerType)
        {
            return nil
        }
        var inferredTypes: [SymbolID: TypeID] = [:]
        func inferredType(for property: SymbolID) -> TypeID? {
            if let cached = inferredTypes[property] { return cached }
            guard let declared = sema.symbols.propertyType(for: property),
                  let getter = sema.symbols.extensionPropertyGetterAccessor(for: property),
                  sema.symbols.functionSignature(for: getter) != nil,
                  let resolution = resolveExtensionPropertyReferenceType(
                      property, receiverType: receiverType, fallbackPropertyType: declared,
                      sema: sema, interner: interner
                  ),
                  resolution.valueType != sema.types.errorType,
                  !sema.types.typeContainsAnyTypeParam(resolution.valueType),
                  let inferred = kPropertyReferenceType(
                      ownerType: ownerType, valueType: resolution.valueType,
                      isMutable: isPropertySetterAccessible(property, ctx: ctx),
                      sema: sema, interner: interner
                  )
            else { return nil }
            inferredTypes[property] = inferred
            return inferred
        }
        // A nearer unresolved declaration is not evidence that its tier is
        // contextually inapplicable.
        guard nearest.allSatisfy({ inferredType(for: $0) != nil }) else { return nil }
        func matches(_ property: SymbolID) -> Bool {
            guard matchingReceiver(property),
                  let symbol = ctx.cachedSymbol(property),
                  ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol,
                      usageRange: range
                  ),
                  let inferred = inferredType(for: property)
            else { return false }
            let result = resolvedPropertyReferenceResultType(
                expectedType: expectedType, inferredType: inferred,
                sema: sema, interner: interner
            )
            return sema.types.isSubtype(result, expectedType)
        }
        let matchingNearest = nearest.filter(matches)
        let contextual = matchingNearest.isEmpty
            ? ctx.cachedScopeLookup(member, matching: matches)
            : matchingNearest
        guard !contextual.isEmpty else { return nil }
        if contextual.count == 1 { return .selected(contextual[0]) }

        // Rank viable getters within one lexical tier using the same ordinary
        // property ranking and overload resolution as property reads.
        let propertyForGetter = Dictionary(contextual.compactMap { property in
            sema.symbols.extensionPropertyGetterAccessor(for: property).map { ($0, property) }
        }, uniquingKeysWith: { first, _ in first })
        guard propertyForGetter.count == contextual.count else { return nil }
        let getters = contextual.compactMap { sema.symbols.extensionPropertyGetterAccessor(for: $0) }
        let ranked = driver.callChecker.rankExtensionPropertyGetterCandidates(
            getters, propertyForGetter: propertyForGetter, receiverType: receiverType,
            calleeName: member, range: range, ctx: ctx
        )
        let resolved = ctx.resolver.resolveCall(
            candidates: ranked,
            call: CallExpr(
                range: range, calleeName: member, args: [],
                dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
            ),
            expectedType: nil,
            implicitReceiverType: driver.callChecker.resolvedBuilderInferenceType(receiverType, ctx: ctx),
            ctx: sema
        )
        if let diagnostic = resolved.diagnostic, diagnostic.code == "KSWIFTK-SEMA-0003" {
            return .ambiguous(diagnostic)
        }
        guard resolved.diagnostic == nil, let chosen = resolved.chosenCallee,
              let property = propertyForGetter[chosen]
        else { return nil }
        return .selected(property)
    }

    private func bindExtensionPropertyGetterSpecialization(
        _ id: ExprID,
        propertySymbol: SymbolID,
        specialization: ContextualCallableReferenceBinding?,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) {
        if let specialization,
           let getter = ctx.sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
        {
            bindCallableReferenceBinding(
                id, target: getter, specialization: specialization,
                range: range, ctx: ctx
            )
        }
    }

    private func resolveExtensionPropertyReferenceType(
        _ propertySymbol: SymbolID,
        receiverType: TypeID,
        fallbackPropertyType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> (valueType: TypeID, specialization: ContextualCallableReferenceBinding?)? {
        guard let getter = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol),
              let signature = sema.symbols.functionSignature(for: getter)
        else {
            return (fallbackPropertyType, nil)
        }
        guard !signature.typeParameterSymbols.isEmpty else {
            return (fallbackPropertyType, nil)
        }
        guard let specialization = driver.helpers.contextualCallableReferenceBinding(
            for: signature,
            bindReceiver: false,
            boundReceiver: (propertySymbol, receiverType),
            expectedFunctionType: nil,
            interner: interner,
            sema: sema
        ), case let .functionType(functionType) = sema.types.kind(of: specialization.functionType)
        else {
            return nil
        }
        return (functionType.returnType, specialization)
    }

    private func bindPropertyCallableRef(
        _ id: ExprID,
        propertySymbol: SymbolID,
        ownerType: TypeID?,
        expectedType: TypeID?,
        range: SourceRange,
        ctx: TypeInferenceContext,
        resolvedPropertyType: TypeID? = nil
    ) -> TypeID {
        let sema = ctx.sema
        let interner = ctx.interner
        let getterAccessor = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
        if sema.symbols.functionSignature(for: getterAccessor)?.contextReceiverTypes.isEmpty == false {
            sema.diagnostics.error(
                "KSWIFTK-TYPE-0001",
                "Callable references to properties with context parameters are not supported.",
                range: range
            )
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }

        var propertyType = resolvedPropertyType
            ?? sema.symbols.propertyType(for: propertySymbol)
            ?? sema.types.errorType
        if resolvedPropertyType == nil,
           let ownerType,
           let owner = sema.symbols.parentSymbol(for: propertySymbol)
        {
            propertyType = driver.helpers.resolveMemberPropertyType(
                propertyType,
                receiverType: ownerType,
                ownerSymbol: owner,
                sema: sema
            )
        }
        let isMutable = isPropertySetterAccessible(propertySymbol, ctx: ctx)
        let inferredType = kPropertyReferenceType(
            ownerType: ownerType,
            valueType: propertyType,
            isMutable: isMutable,
            sema: sema,
            interner: interner
        ) ?? propertyType
        let resultType = resolvedPropertyReferenceResultType(
            expectedType: expectedType,
            inferredType: inferredType,
            sema: sema,
            interner: interner
        )
        sema.bindings.bindIdentifier(id, symbol: propertySymbol)
        sema.bindings.bindCallableTarget(id, target: .symbol(propertySymbol))
        sema.bindings.bindCallableRefKind(id, kind: .propertyRef)
        if ownerType != nil {
            sema.bindings.markUnboundCallableRef(id)
        } else {
            sema.bindings.unmarkUnboundCallableRef(id)
        }
        markPropertyReferenceSamConversionIfNeeded(
            id,
            expectedType: expectedType,
            resultType: resultType,
            sema: sema
        )
        sema.bindings.bindExprType(id, type: resultType)
        return resultType
    }

    private func prefersBoundPropertyReferenceShape(
        propertySymbol: SymbolID,
        ownerType: TypeID,
        unboundValueType: TypeID,
        boundValueType: TypeID,
        expectedType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let interner = ctx.interner
        let isMutable = isPropertySetterAccessible(propertySymbol, ctx: ctx)
        let unboundShape = kPropertyReferenceType(
            ownerType: ownerType,
            valueType: unboundValueType,
            isMutable: isMutable,
            sema: sema,
            interner: interner
        )
        let boundShape = kPropertyReferenceType(
            ownerType: nil,
            valueType: boundValueType,
            isMutable: isMutable,
            sema: sema,
            interner: interner
        )
        guard let boundShape, sema.types.isSubtype(boundShape, expectedType) else { return false }
        return unboundShape.map { !sema.types.isSubtype($0, expectedType) } ?? true
    }

    private func kPropertyReferenceType(
        ownerType: TypeID?,
        valueType: TypeID,
        isMutable: Bool,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let reflectPkg = [interner.intern("kotlin"), interner.intern("reflect")]
        let interfaceName: String
        let typeArgs: [TypeArg]
        if let ownerType {
            interfaceName = isMutable ? "KMutableProperty1" : "KProperty1"
            typeArgs = [.invariant(ownerType), .invariant(valueType)]
        } else {
            interfaceName = isMutable ? "KMutableProperty0" : "KProperty0"
            typeArgs = [.invariant(valueType)]
        }
        guard let interfaceSymbol = sema.symbols.lookup(fqName: reflectPkg + [interner.intern(interfaceName)]) else {
            return nil
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: interfaceSymbol,
            args: typeArgs,
            nullability: .nonNull
        )))
    }

    private func isPropertySetterAccessible(_ propertySymbol: SymbolID, ctx: TypeInferenceContext) -> Bool {
        guard let property = ctx.sema.symbols.symbol(propertySymbol),
              property.flags.contains(.mutable)
        else {
            return false
        }
        guard let setterVisibility = ctx.sema.symbols.propertySetterVisibility(for: propertySymbol) else {
            return ctx.visibilityChecker.isAccessible(
                property,
                fromFile: ctx.currentFileID,
                enclosingClass: ctx.enclosingClassSymbol
            )
        }
        let setter = SemanticSymbol(
            id: property.id,
            kind: property.kind,
            name: property.name,
            fqName: property.fqName,
            declSite: property.declSite,
            visibility: setterVisibility,
            flags: property.flags
        )
        return ctx.visibilityChecker.isAccessible(
            setter,
            fromFile: ctx.currentFileID,
            enclosingClass: ctx.enclosingClassSymbol
        )
    }

    /// KSP-496: a *property* callable reference used in a fun-interface
    /// position (`fun interface IntFromC { fun apply(c: C): Int }` +
    /// `useSam(C::v)`) needs the same SAM-conversion bookkeeping BUG-164 added
    /// for function references. `resolvedPropertyReferenceResultType` already
    /// adopts the interface as the reference's type, but `lowerCallableRefExpr`
    /// only builds the wrapper object that makes interface dispatch work when
    /// `isSamConversion` is set — without it the raw tagged callable value was
    /// handed to the interface parameter and the call panicked at runtime
    /// ("Virtual dispatch failed: method not found in vtable/itable").
    private func markPropertyReferenceSamConversionIfNeeded(
        _ id: ExprID,
        expectedType: TypeID?,
        resultType: TypeID,
        sema: SemaModule
    ) {
        guard let expectedType,
              resultType == expectedType,
              let samFunctionType = driver.helpers.samFunctionType(for: expectedType, sema: sema)
        else {
            return
        }
        sema.bindings.markSamConversion(id)
        sema.bindings.bindSamInterfaceType(id, type: expectedType)
        sema.bindings.bindSamUnderlyingFunctionType(
            id,
            type: sema.types.make(.functionType(samFunctionType))
        )
    }

    private func resolvedPropertyReferenceResultType(
        expectedType: TypeID?,
        inferredType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        guard let expectedType else {
            return inferredType
        }
        if case .functionType = sema.types.kind(of: expectedType) {
            // A concrete function-type expectation is only safe to adopt when
            // the reference's own `KPropertyN` type is a subtype of it via the
            // `KPropertyN` → `FunctionN` inheritance path (KUU-1195). The
            // previous unconditional trust accepted signature mismatches
            // (`supply(Box::value)` for a `() -> Int` parameter, receiver or
            // return-type mismatches) whose binaries then crashed at runtime
            // on invoke. On a mismatch keep the real inferred type so the
            // caller's own subtype check reports the failure. When the
            // expected type still mentions type parameters (a generic call
            // signature whose arguments are being inferred), returning the
            // concrete `KMutablePropertyN`/`KPropertyN` type instead lets the
            // argument constraint `KMutableProperty1<Box,Int> <: (T) -> R`
            // actually bind `T`/`R` through the `FunctionN` supertype — the
            // adopted `(T) -> R` would decompose to a vacuous self-constraint
            // and leave `R` unbound. A non-`KPropertyN` inferred type means
            // `kotlin.reflect` was unavailable; keep trusting then too.
            if sema.types.typeContainsAnyTypeParam(expectedType) {
                if isConcreteKPropertyReferenceShape(inferredType, sema: sema, interner: interner) {
                    return inferredType
                }
                return expectedType
            }
            if isConcreteKPropertyReferenceShape(inferredType, sema: sema, interner: interner),
               !sema.types.isSubtype(inferredType, expectedType)
            {
                return inferredType
            }
            if case let .functionType(expectedFunction) = sema.types.kind(of: expectedType),
               isConcreteKPropertyReferenceShape(inferredType, sema: sema, interner: interner),
               case let .classType(propertyClass) = sema.types.kind(of: sema.types.makeNonNullable(inferredType)),
               let valueArgument = propertyClass.args.last,
               let valueType = kPropertyValueType(valueArgument),
               valueType != expectedFunction.returnType,
               sema.types.isSubtype(valueType, expectedFunction.returnType)
            {
                return sema.types.make(.functionType(FunctionType(
                    contextReceivers: expectedFunction.contextReceivers,
                    receiver: expectedFunction.receiver,
                    params: expectedFunction.params,
                    returnType: valueType,
                    isSuspend: expectedFunction.isSuspend,
                    isCallableReference: expectedFunction.isCallableReference,
                    nullability: expectedFunction.nullability,
                    throws: expectedFunction.throws
                )))
            }
            return expectedType
        }
        if let samFunctionType = driver.helpers.samFunctionType(for: expectedType, sema: sema) {
            let samFunctionTypeID = sema.types.make(.functionType(samFunctionType))
            if !sema.types.typeContainsAnyTypeParam(expectedType),
               isConcreteKPropertyReferenceShape(inferredType, sema: sema, interner: interner),
               !sema.types.isSubtype(inferredType, samFunctionTypeID),
               !sema.types.isSubtype(
                   inferredType,
                   driver.helpers.contextFlattenedFunctionType(samFunctionTypeID, sema: sema)
               )
            {
                return inferredType
            }
            return expectedType
        }
        guard isConcreteKPropertyReferenceShape(expectedType, sema: sema, interner: interner) else {
            return inferredType
        }
        guard isConcreteKPropertyReferenceShape(inferredType, sema: sema, interner: interner) else {
            return expectedType
        }
        if sema.types.typeContainsAnyTypeParam(expectedType)
            || !sema.types.isSubtype(inferredType, expectedType)
        {
            return inferredType
        }
        return expectedType
    }

    private func kPropertyValueType(_ argument: TypeArg) -> TypeID? {
        switch argument {
        case let .invariant(type), let .out(type), let .in(type):
            type
        case .star:
            nil
        }
    }

    private func isConcreteKPropertyReferenceShape(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              let symbol = sema.symbols.symbol(classType.classSymbol)
        else {
            return false
        }
        return KnownCompilerNames(interner: interner).isConcreteKPropertyReferenceName(symbol.name)
    }

    private func isConcreteKFunctionReferenceShape(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              let symbol = sema.symbols.symbol(classType.classSymbol),
              Array(symbol.fqName.dropLast()) == ["kotlin", "reflect"].map(interner.intern)
        else {
            return false
        }
        let prefix = "KFunction"
        let name = interner.resolve(symbol.name)
        guard name.hasPrefix(prefix),
              let arity = Int(name.dropFirst(prefix.count)),
              (0 ... 22).contains(arity)
        else {
            return false
        }
        return classType.args.count == arity + 1
    }
}
