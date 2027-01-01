struct MemberPropertyLookupResult: Sendable {
    let symbol: SymbolID
    let type: TypeID
    let writeSymbol: SymbolID?
}

private struct InheritedMemberPropertyCandidate {
    let symbol: SymbolID
    let owner: SymbolID
    let declaredType: TypeID
}

extension TypeCheckHelpers {
    private struct MemberDispatchKey: Hashable, CustomStringConvertible {
        let name: InternedString
        let extensionReceiverType: TypeID?
        let parameterTypes: [TypeID]
        let varargFlags: [Bool]
        let methodTypeParameterCount: Int
        let methodUpperBounds: [[TypeID]]
        let isSuspend: Bool

        var description: String {
            return "\(name):\(parameterTypes.count)"
        }
    }

    func substituteAliasArg(
        _ arg: TypeArg,
        argSubstitution: [SymbolID: TypeArg],
        sema: SemaModule
    ) -> TypeArg {
        let inner: TypeID
        switch arg {
        case let .invariant(type), let .out(type), let .in(type):
            inner = type
        case .star:
            return .star
        }
        guard case let .typeParam(tp) = sema.types.kind(of: inner),
              let replacement = argSubstitution[tp.symbol]
        else {
            return arg.mapTypes { applyAliasSubstitution($0, argSubstitution: argSubstitution, sema: sema) }
        }
        if case .invariant = arg {
            if tp.nullability == .nullable {
                return replacement.mapTypes { applyNullabilityForTypeCheck($0, types: sema.types) }
            }
            return replacement
        }
        if case .star = replacement { return .star }
        let innerType = typeArgInnerTypeForCheck(replacement)
        let resolved = tp.nullability == .nullable ? applyNullabilityForTypeCheck(innerType, types: sema.types) : innerType
        return arg.mapTypes { _ in resolved }
    }

    func applyNullabilityForTypeCheck(_ typeID: TypeID, types: TypeSystem) -> TypeID {
        switch types.kind(of: typeID) {
        case .primitive, .stringStruct, .classType, .typeParam, .kClassType:
            return types.makeNullable(typeID)
        case let .functionType(ft):
            return types.make(.functionType(FunctionType(contextReceivers: ft.contextReceivers, receiver: ft.receiver, params: ft.params, returnType: ft.returnType, isSuspend: ft.isSuspend, isCallableReference: ft.isCallableReference, nullability: .nullable)))
        case .any, .unit, .nullableUnit, .platformUnit, .nothing:
            let nullable = types.makeNullable(typeID)
            if nullable == typeID {
                return types.isSubtype(types.nullableNothingType, typeID) ? typeID : types.nullableAnyType
            }
            return nullable
        default:
            return types.nullableAnyType
        }
    }

    func typeArgInnerTypeForCheck(_ arg: TypeArg) -> TypeID {
        switch arg {
        case let .invariant(inner), let .out(inner), let .in(inner):
            inner
        case .star:
            TypeID.invalid
        }
    }

    func resolveExplicitTypeArgs(
        _ typeArgRefs: [TypeRefID],
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner,
        scope: Scope? = nil,
        diagnostics: DiagnosticEngine? = nil,
        inferenceContext: TypeInferenceContext? = nil,
        usageRange: SourceRange? = nil
    ) -> [TypeID] {
        return typeArgRefs.map { typeRefID in
            guard !isExplicitTypeInferencePlaceholder(typeRefID, ast: ast, interner: interner) else {
                return TypeID.invalid
            }
            return resolveTypeRef(typeRefID, ast: ast, sema: sema, interner: interner, scope: scope, diagnostics: diagnostics, inferenceContext: inferenceContext, usageRange: usageRange)
        }
    }

    func isExplicitTypeInferencePlaceholder(
        _ typeRefID: TypeRefID,
        ast: ASTModule,
        interner: StringInterner
    ) -> Bool {
        guard let namedType = ast.arena.typeRef(typeRefID)?.namedType,
              namedType.path.count == 1,
              namedType.args.isEmpty,
              !namedType.nullable
        else {
            return false
        }
        return namedType.path[0] == KnownCompilerNames(interner: interner).underscore
    }

    func isTerminatingExpr(_ expr: Expr) -> Bool {
        switch expr {
        case .returnExpr:
            true
        case .throwExpr:
            true
        default:
            false
        }
    }


    func compoundAssignToBinaryOp(_ op: CompoundAssignOp) -> BinaryOp {
        switch op {
        case .plusAssign: .add
        case .minusAssign: .subtract
        case .timesAssign: .multiply
        case .divAssign: .divide
        case .modAssign: .modulo
        }
    }

    func nominalSymbol(of type: TypeID, types: TypeSystem) -> SymbolID? {
        switch types.kind(of: type) {
        case .unit, .nullableUnit, .platformUnit:
            return types.unitClassSymbol
        case let .classType(classType):
            return classType.classSymbol
        case let .intersection(parts):
            for part in parts {
                if let symbol = nominalSymbol(of: part, types: types) {
                    return symbol
                }
            }
            return nil
        default:
            return nil
        }
    }

    func jvmProtectedReceiverClass(of type: TypeID, types: TypeSystem, symbols: SymbolTable) -> SymbolID? {
        var visitedTypeParameters: Set<SymbolID> = []

        func firstErasedNominal(_ type: TypeID) -> SymbolID? {
            switch types.kind(of: type) {
            case let .typeParam(typeParameter):
                guard visitedTypeParameters.insert(typeParameter.symbol).inserted else { return nil }
                let bounds = typeParameter.capture.map { [$0.upper] }
                    ?? symbols.typeParameterUpperBounds(for: typeParameter.symbol)
                guard let firstBound = bounds.first else { return types.anyClassSymbol }
                return firstErasedNominal(firstBound)
            case let .intersection(parts):
                for part in parts {
                    if let symbol = firstErasedNominal(part) { return symbol }
                }
                return nil
            default:
                return nominalSymbol(of: type, types: types)
            }
        }

        return firstErasedNominal(type)
    }

    func allNominalSymbols(
        of type: TypeID,
        types: TypeSystem,
        symbols: SymbolTable,
        interner: StringInterner? = nil
    ) -> [SymbolID] {
        var visited = Set<SymbolID>()
        return allNominalSymbolsImpl(
            of: type, types: types, symbols: symbols, interner: interner, visited: &visited
        )
    }

    private func allNominalSymbolsImpl(
        of type: TypeID,
        types: TypeSystem,
        symbols: SymbolTable,
        interner: StringInterner?,
        visited: inout Set<SymbolID>
    ) -> [SymbolID] {
        switch types.kind(of: type) {
        case .unit, .nullableUnit, .platformUnit:
            return types.unitClassSymbol.map { [$0] } ?? []
        case .any:
            // `Any` and `Any?` are canonical builtin types without a classType
            // wrapper, but `toString`/`hashCode`/`equals` are their members.
            // Other builtin kinds deliberately stay rootless here: mapping
            // e.g. `.stringStruct` to `kotlin.String` would also expose the
            // whole CharSequence member surface and rebind existing calls.
            return types.anyClassSymbol.map { [$0] } ?? []
        case let .classType(classType):
            return [classType.classSymbol]
        case let .functionType(functionType):
            return functionType.isCallableReference
                ? types.kFunctionInterfaceSymbol.map { [$0] } ?? []
                : []
        case let .primitive(primitive, _):
            // Primitive values use dedicated TypeIDs, but their synthetic class
            // symbols carry the compiler-owned Comparable conformance and source
            // member surface needed for ordinary member lookup.
            // `kotlin.UInt`/`kotlin.ULong`/`kotlin.UByte`/`kotlin.UShort` are
            // shared with the bundled constructor helpers (`fun UInt(data: Int)`);
            // an imported-library index can materialize the function ahead of the
            // class, so resolve the nominal symbol explicitly (KUU-3143).
            guard let interner,
                  let primitiveSymbol = symbols.lookupNominal(fqName: [
                interner.intern("kotlin"),
                interner.intern(primitive.kotlinName)
            ]) else {
                return []
            }
            return [primitiveSymbol]
        case .kClassType:
            if let kClassSymbol = types.kClassInterfaceSymbol {
                return [kClassSymbol]
            }
            return []
        case let .intersection(parts):
            return parts.flatMap {
                allNominalSymbolsImpl(
                    of: $0, types: types, symbols: symbols, interner: interner, visited: &visited
                )
            }
        case let .typeParam(typeParam):
            if let capture = typeParam.capture {
                return allNominalSymbolsImpl(
                    of: capture.upper, types: types, symbols: symbols, interner: interner, visited: &visited
                )
            }
            guard visited.insert(typeParam.symbol).inserted else { return [] }
            let bounds = symbols.typeParameterUpperBounds(for: typeParam.symbol)
            if bounds.isEmpty {
                return types.anyClassSymbol.map { [$0] } ?? []
            }
            return bounds.flatMap {
                allNominalSymbolsImpl(
                    of: $0, types: types, symbols: symbols, interner: interner, visited: &visited
                )
            }
        default:
            return []
        }
    }

    private func actualImplementationNominalSymbols(
        of receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        guard case let .classType(classType) = sema.types.kind(of: receiverType),
              let receiverSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            return []
        }

        let aliasID: SymbolID?
        if receiverSymbol.kind == .typeAlias {
            aliasID = receiverSymbol.id
        } else if receiverSymbol.flags.contains(.expectDeclaration),
                  let actualID = sema.symbols.actualSymbol(for: receiverSymbol.id),
                  let actualSymbol = sema.symbols.symbol(actualID)
        {
            if actualSymbol.kind == .class {
                return [actualID]
            }
            aliasID = actualSymbol.kind == .typeAlias ? actualID : nil
        } else {
            aliasID = nil
        }
        guard let aliasID,
              let expandedType = expandTypeAlias(
                  aliasID,
                  typeArgs: classType.args,
                  sema: sema,
                  visited: [],
                  depth: 0
              )
        else {
            return []
        }

        return allNominalSymbols(
            of: expandedType,
            types: sema.types,
            symbols: sema.symbols,
            interner: interner
        )
    }

    func isOwnedStructuralStringOperator(
        _ symbol: SemanticSymbol,
        receiverType: TypeID,
        sema: SemaModule
    ) -> Bool {
        guard case .stringStruct = sema.types.kind(of: receiverType),
              let owner = sema.types.stringClassSymbol
        else { return false }
        return sema.symbols.parentSymbol(for: symbol.id) == owner
            && symbol.flags.contains([.synthetic, .operatorFunction])
            && !symbol.flags.contains(.extensionMemberAlias)
    }

    func collectMemberFunctionCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        allowedOwnerSymbols: Set<SymbolID>? = nil,
        includeUnattachedPackageExtensions: Bool = false,
        interner: StringInterner
    ) -> [SymbolID] {
        // Super lookup filters implementations, but defaults still belong to
        // the receiver's inherited callable scope. Populate it even on a cold
        // lookup so optional varargs cannot bypass the super-call prohibition.
        if allowedOwnerSymbols != nil {
            _ = collectMemberFunctionCandidates(
                named: calleeName, receiverType: receiverType, sema: sema,
                includeUnattachedPackageExtensions: includeUnattachedPackageExtensions,
                interner: interner
            )
        }
        let nominalRoots = allNominalSymbols(
            of: receiverType,
            types: sema.types,
            symbols: sema.symbols,
            interner: interner
        ) + actualImplementationNominalSymbols(
            of: receiverType,
            sema: sema,
            interner: interner
        )

        let ownersInLookupOrder = memberFunctionLookupOwners(
            roots: nominalRoots, allowedOwners: allowedOwnerSymbols, sema: sema
        )

        var candidatesByKey: [MemberDispatchKey: [(symbol: SymbolID, owner: SymbolID, depth: Int)]] = [:]
        var keyOrder: [MemberDispatchKey] = []
        var methodParametersByKey: [MemberDispatchKey: [SymbolID]] = [:]
        var seenCandidates: Set<SymbolID> = []

        struct DispatchSubstitutionKey: Hashable {
            let receiver: TypeID
            let owner: SymbolID
        }

        // The receiver/owner specialization is the same for every signature
        // in an overload group, including its method bounds. Keep this cache
        // within a single lookup: symbol signatures and type metadata can
        // change between type-checking passes.
        struct DispatchSubstitution {
            let typeVarBySymbol: [SymbolID: TypeVarID]
            let substitution: [TypeVarID: TypeID]
        }
        var dispatchSubstitutions: [DispatchSubstitutionKey: DispatchSubstitution] = [:]
        var unchangedDispatchOwners: Set<DispatchSubstitutionKey> = []

        func dispatchTypes(
            _ declaredTypes: [TypeID],
            owner: SymbolID,
            from receiver: TypeID? = nil
        ) -> [TypeID] {
            guard !declaredTypes.isEmpty else { return declaredTypes }
            let nonNullReceiver = sema.types.makeNonNullable(receiver ?? receiverType)
            guard case let .classType(classType) = sema.types.kind(of: nonNullReceiver) else {
                return declaredTypes
            }
            let key = DispatchSubstitutionKey(receiver: nonNullReceiver, owner: owner)
            let specialization: DispatchSubstitution
            if let cached = dispatchSubstitutions[key] {
                specialization = cached
            } else {
                guard !unchangedDispatchOwners.contains(key) else { return declaredTypes }
                let ownerTypeParamSymbols = sema.types.allTypeParameterSymbols(for: owner)
                guard !ownerTypeParamSymbols.isEmpty,
                      sema.types.isNominalSubtypeSymbol(classType.classSymbol, of: owner),
                      let ownerTypeArgs = sema.types.liftedNominalSupertypeArgs(
                          from: classType,
                          to: owner
                      )
                else {
                    unchangedDispatchOwners.insert(key)
                    return declaredTypes
                }
                let typeVarBySymbol = sema.types.makeTypeVarBySymbol(ownerTypeParamSymbols)
                var substitution: [TypeVarID: TypeID] = [:]
                for (index, typeParamSymbol) in ownerTypeParamSymbols.enumerated() {
                    guard index < ownerTypeArgs.count,
                          let typeVar = typeVarBySymbol[typeParamSymbol]
                    else {
                        continue
                    }
                    switch ownerTypeArgs[index] {
                    case let .invariant(inner), let .out(inner), let .in(inner):
                        substitution[typeVar] = inner
                    case .star:
                        substitution[typeVar] = sema.types.nullableAnyType
                    }
                }
                guard !substitution.isEmpty else {
                    unchangedDispatchOwners.insert(key)
                    return declaredTypes
                }
                specialization = DispatchSubstitution(
                    typeVarBySymbol: typeVarBySymbol, substitution: substitution
                )
                dispatchSubstitutions[key] = specialization
            }
            return declaredTypes.map {
                sema.types.substituteTypeParameters(
                    in: $0,
                    substitution: specialization.substitution,
                    typeVarBySymbol: specialization.typeVarBySymbol
                )
            }
        }

        func mostSpecificReturnCandidates(
            _ candidates: [(symbol: SymbolID, owner: SymbolID, depth: Int)],
            alignedMethodParameters: [SymbolID],
            nominalAbstractInterfaces: Bool = false
        ) -> [(symbol: SymbolID, owner: SymbolID, depth: Int)] {
            guard candidates.count > 1 else { return candidates }
            let intersectionParts: [TypeID]?
            switch sema.types.kind(of: receiverType) {
            case .classType where nominalAbstractInterfaces:
                guard allowedOwnerSymbols == nil, candidates.allSatisfy({ candidate in
                    sema.symbols.symbol(candidate.owner)?.kind == .interface
                        && sema.symbols.symbol(candidate.symbol)?.flags.contains(.abstractType) == true
                }) else { return candidates }
                intersectionParts = nil
            case let .intersection(parts):
                intersectionParts = parts
            case let .typeParam(typeParameter):
                let upperBounds = typeParameter.capture.map { [$0.upper] }
                    ?? sema.symbols.typeParameterUpperBounds(for: typeParameter.symbol)
                let parts = upperBounds.flatMap { bound -> [TypeID] in
                    if case let .intersection(nested) = sema.types.kind(of: bound) {
                        return nested
                    }
                    return [bound]
                }
                guard parts.count > 1 else {
                    return candidates
                }
                intersectionParts = parts
            default:
                return candidates
            }

            let returnTypes: [(symbol: SymbolID, type: TypeID)] = candidates.compactMap { candidate in
                guard let signature = sema.symbols.functionSignature(for: candidate.symbol) else {
                    return nil
                }
                let specializedReceiver: TypeID
                if let intersectionParts {
                    let matchingParts = intersectionParts.filter {
                        allNominalSymbols(of: $0, types: sema.types, symbols: sema.symbols, interner: interner)
                            .contains(candidate.owner)
                    }
                    guard matchingParts.count == 1 else { return nil }
                    specializedReceiver = matchingParts[0]
                } else {
                    specializedReceiver = receiverType
                }
                guard let specializedReturnType = dispatchTypes(
                    [signature.returnType], owner: candidate.owner, from: specializedReceiver
                ).first else { return nil }
                let methodParameters = Array(
                    signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount)
                )
                guard methodParameters.count == alignedMethodParameters.count else {
                    return nil
                }
                let alignedReturnType = alphaAlignedMethodType(
                    specializedReturnType,
                    sourceParameters: methodParameters,
                    targetParameters: alignedMethodParameters,
                    types: sema.types
                )
                return (candidate.symbol, alignedReturnType)
            }
            guard returnTypes.count == candidates.count else {
                return candidates
            }

            let lessSpecificSymbols = Set(returnTypes.compactMap { candidate -> SymbolID? in
                let hasMoreSpecificReturn = returnTypes.contains { other in
                    other.symbol != candidate.symbol
                        && sema.types.isSubtype(other.type, candidate.type)
                        && !sema.types.isSubtype(candidate.type, other.type)
                }
                return hasMoreSpecificReturn ? candidate.symbol : nil
            })
            let filtered = candidates.filter { !lessSpecificSymbols.contains($0.symbol) }
            return filtered.isEmpty ? candidates : filtered
        }

        // An authored compiler-owned primitive member keeps its real
        // lexical/package owner for source linkage and debug metadata. The
        // canonical primitive receiver is its authority for member lookup.
        let primitiveReceiver = sema.types.makeNonNullable(receiverType)
        let primitiveOwner: SymbolID? = if case .primitive = sema.types.kind(of: primitiveReceiver) {
            nominalRoots.first
        } else { nil }

        func appendCandidates(
            owner: SymbolID,
            ownerFQName: [InternedString],
            depth: Int,
            requireReceiverSubtype: Bool,
            acceptsSymbol: (SemanticSymbol) -> Bool = { _ in true }
        ) {
            let memberFQName = ownerFQName + [calleeName]
            var members = sema.symbols.lookupAll(fqName: memberFQName)
            var authoredPrimitiveMembers: Set<SymbolID> = []
            if owner == primitiveOwner {
                // The package FQName uses the existing exact symbol index,
                // while the marked declaration's receiver identifies the
                // actual primitive member. Never elevate unrelated extensions.
                let sourceFQName = Array(ownerFQName.dropLast()) + [calleeName]
                for candidate in sema.symbols.lookupAll(fqName: sourceFQName) {
                    // Compact-index shells omit annotation bodies. Demand only
                    // the exact imported stdlib zero-arity receiver-owner row;
                    // import materialization validates the marker and signature.
                    if sema.symbols.isImportedStdlibSymbol(candidate),
                       let shape = sema.symbols.importedMemberIndexShape(for: candidate),
                       shape.arity == 0, shape.receiverOwnerFQName == ownerFQName {
                        _ = sema.symbols.functionSignature(for: candidate)
                    }
                    guard let symbol = sema.symbols.symbol(candidate),
                          symbol.flags.contains(.compilerDefinedMember),
                          sema.symbols.isSourceBackedSymbol(candidate),
                          !sema.symbols.isSyntheticStubSymbol(candidate),
                          sema.symbols.functionSignature(for: candidate)?.receiverType == primitiveReceiver
                    else { continue }
                    authoredPrimitiveMembers.insert(candidate)
                    members.append(candidate)
                }
            }
            for candidate in members {
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function, acceptsSymbol(symbol),
                      !symbol.flags.contains(.requiresLexicalExtensionScope),
                      let signature = sema.symbols.functionSignature(for: candidate),
                      let signatureReceiverType = signature.receiverType
                else {
                    continue
                }
                // Kotlin member scope: a `private` member is not inherited, so
                // it is only a member candidate on the nominal that declares
                // it (depth 0). An inherited private member must not win the
                // receiver over an outer `this` that owns the same name — e.g.
                // a private method of the superclass called inside
                // `object : Super()` targets the enclosing instance
                // (KUU-3212).
                if symbol.visibility == .private, depth > 0 {
                    continue
                }
                let parentMatchesOwner = sema.symbols.parentSymbol(for: candidate) == owner
                let isUnattachedPackageExtension = includeUnattachedPackageExtensions
                    && sema.symbols.parentSymbol(for: candidate) == nil
                    && sema.symbols.symbol(owner)?.kind == .package
                guard parentMatchesOwner || isUnattachedPackageExtension || authoredPrimitiveMembers.contains(candidate) else {
                    continue
                }
                guard seenCandidates.insert(candidate).inserted else {
                    continue
                }
                if requireReceiverSubtype,
                   !sema.types.isSubtype(receiverType, signatureReceiverType)
                {
                    let isRangeUntil = calleeName == interner.intern("rangeUntil")
                        && ownerFQName == [interner.intern("kotlin"), interner.intern("ranges")]
                    let genericReceiver = if isRangeUntil,
                                             case .typeParam = sema.types.kind(of: sema.types.makeNonNullable(signatureReceiverType)) {
                        true
                    } else {
                        false
                    }
                    if !genericReceiver {
                        continue
                    }
                }
                let methodParameters = Array(signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount))
                let extensionReceiverType: TypeID? = if sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil {
                    nil
                } else {
                    dispatchTypes([signatureReceiverType], owner: owner).first
                }
                let parameterTypes = dispatchTypes(signature.parameterTypes, owner: owner)
                let upperBounds = methodTypeParameterBounds(signature, types: sema.types).map {
                    dispatchTypes($0, owner: owner)
                }
                var key = MemberDispatchKey(
                    name: calleeName,
                    extensionReceiverType: extensionReceiverType,
                    parameterTypes: parameterTypes,
                    varargFlags: OverloadResolver.normalizeFlags(
                        signature.valueParameterIsVararg, count: parameterTypes.count
                    ),
                    methodTypeParameterCount: methodParameters.count,
                    methodUpperBounds: upperBounds,
                    isSuspend: signature.isSuspend
                )
                if !methodParameters.isEmpty, let alignedKey = keyOrder.first(where: { existing in
                    guard existing.isSuspend == signature.isSuspend,
                          existing.varargFlags == key.varargFlags,
                          existing.methodTypeParameterCount == methodParameters.count,
                          let targetParameters = methodParametersByKey[existing]
                    else { return false }
                    func aligned(_ type: TypeID) -> TypeID {
                        alphaAlignedMethodType(type, sourceParameters: methodParameters,
                                               targetParameters: targetParameters, types: sema.types)
                    }
                    let extensionReceiverMatches: Bool
                    if let extensionReceiverType, let existingReceiverType = existing.extensionReceiverType {
                        extensionReceiverMatches = methodIdentityParameterTypesMatch(
                            candidateParameterTypes: [existingReceiverType],
                            interfaceParameterTypes: [aligned(extensionReceiverType)],
                            types: sema.types
                        )
                    } else {
                        extensionReceiverMatches = extensionReceiverType == nil && existing.extensionReceiverType == nil
                    }
                    guard extensionReceiverMatches else { return false }
                    return methodIdentityParameterTypesMatch(candidateParameterTypes: existing.parameterTypes,
                                                             interfaceParameterTypes: parameterTypes.map(aligned), types: sema.types)
                        && methodUpperBoundSetsMatch(upperBounds.map { $0.map(aligned) }, existing.methodUpperBounds, types: sema.types)
                }) {
                    key = alignedKey
                }
                if candidatesByKey[key] == nil {
                    keyOrder.append(key)
                    methodParametersByKey[key] = methodParameters
                }
                candidatesByKey[key, default: []].append((candidate, owner, depth))
            }
        }

        let receiverKind = sema.types.kind(of: receiverType)
        if case .primitive = receiverKind {
            let primitiveExtensionPackages: [[InternedString]] = [
                [interner.intern("kotlin")],
                [interner.intern("kotlin"), interner.intern("ranges")],
                [interner.intern("kotlin"), interner.intern("text")],
            ]
            for packageFQName in primitiveExtensionPackages {
                guard let packageSymbol = sema.symbols.lookup(fqName: packageFQName) else {
                    continue
                }
                appendCandidates(
                    owner: packageSymbol,
                    ownerFQName: packageFQName,
                    depth: 0,
                    requireReceiverSubtype: true
                )
            }
        }

        // Structural String can have actual compiler-owned members without
        // inheriting the nominal CharSequence surface as a side effect.
        if case .stringStruct = receiverKind,
           let owner = sema.types.stringClassSymbol,
           let ownerSymbol = sema.symbols.symbol(owner),
           allowedOwnerSymbols?.contains(owner) ?? true {
            appendCandidates(owner: owner, ownerFQName: ownerSymbol.fqName,
                             depth: 0, requireReceiverSubtype: true) { symbol in
                isOwnedStructuralStringOperator(symbol, receiverType: receiverType, sema: sema)
            }
        }

        for (owner, depth) in ownersInLookupOrder {
            guard let ownerSymbol = sema.symbols.symbol(owner) else {
                continue
            }
            appendCandidates(
                owner: owner,
                ownerFQName: ownerSymbol.fqName,
                depth: depth,
                requireReceiverSubtype: false
            )
        }

        var candidates: [SymbolID] = []
        // Overrides hide inherited declarations only for the same dispatch key;
        // arity alone would drop unrelated overloads with the same parameter count.
        var overrideDepthByKey: [MemberDispatchKey: Int] = [:]
        for key in keyOrder {
            guard let grouped = candidatesByKey[key] else { continue }
            for candidate in grouped {
                guard sema.symbols.symbol(candidate.symbol)?.flags.contains(.overrideMember) == true,
                      sema.symbols.functionSignature(for: candidate.symbol) != nil
                else {
                    continue
                }
                overrideDepthByKey[key] = min(overrideDepthByKey[key] ?? candidate.depth, candidate.depth)
            }
        }
        for key in keyOrder {
            guard let grouped = candidatesByKey[key], !grouped.isEmpty else {
                continue
            }
            if let overrideDepth = overrideDepthByKey[key],
               grouped.allSatisfy({ $0.depth > overrideDepth })
            {
                continue
            }
            // A descendant interface override can be reached through a
            // longer path than its overridden ancestor. A shortest-path
            // comparison only applies after eliminating those ancestors.
            let maximal = grouped.filter { candidate in
                guard sema.symbols.symbol(candidate.owner)?.kind == .interface else {
                    return true
                }
                return !grouped.contains { other in
                    other.owner != candidate.owner
                        && sema.symbols.symbol(other.owner)?.kind == .interface
                        && sema.symbols.symbol(other.symbol)?.flags.contains(.overrideMember) == true
                        && sema.types.isNominalSubtypeSymbol(other.owner, of: candidate.owner)
                        && !sema.types.isNominalSubtypeSymbol(candidate.owner, of: other.owner)
                }
            }
            // Unrelated inherited abstract interface declarations can have
            // covariant returns even when the narrower declaration is reached
            // through a longer path. Compare their specialized returns before
            // applying distance; concrete/default implementations retain their
            // existing precedence.
            let covariantMaximal: [(symbol: SymbolID, owner: SymbolID, depth: Int)]
            if case .classType = receiverKind {
                covariantMaximal = mostSpecificReturnCandidates(
                    maximal, alignedMethodParameters: methodParametersByKey[key] ?? [],
                    nominalAbstractInterfaces: true
                )
            } else {
                covariantMaximal = maximal
            }
            let minDepth = covariantMaximal.map(\.depth).min() ?? 0
            let mostSpecificAtDepth = covariantMaximal.filter { $0.depth == minDepth }
            let classBacked = mostSpecificAtDepth.filter { candidate in
                guard let ownerSymbol = sema.symbols.symbol(candidate.owner) else {
                    return false
                }
                return ownerSymbol.kind == .class || ownerSymbol.kind == .enumClass || ownerSymbol.kind == .object
            }
            let winners = mostSpecificReturnCandidates(
                classBacked.isEmpty ? mostSpecificAtDepth : classBacked,
                alignedMethodParameters: methodParametersByKey[key] ?? []
            )
            if allowedOwnerSymbols == nil,
               case .classType = sema.types.kind(of: sema.types.makeNonNullable(receiverType)),
               winners.count == 1, let implementation = classBacked.first,
               implementation.depth > 0,
               sema.symbols.symbol(implementation.symbol)?.flags.contains(.abstractType) == false,
               sema.symbols.memberExtensionOwnerSymbol(for: implementation.symbol) == nil,
               let implementationSignature = sema.symbols.functionSignature(for: implementation.symbol),
               !implementationSignature.valueParameterHasDefaultValues.contains(true)
            {
                let defaultOwners = Set(grouped.compactMap { candidate -> SymbolID? in
                    guard sema.symbols.symbol(candidate.owner)?.kind == .interface,
                          sema.symbols.memberExtensionOwnerSymbol(for: candidate.symbol) == nil,
                          let signature = sema.symbols.functionSignature(for: candidate.symbol),
                          signature.valueParameterHasDefaultValues.contains(true),
                          OverloadResolver.normalizeFlags(signature.valueParameterIsVararg, count: key.parameterTypes.count)
                            == OverloadResolver.normalizeFlags(implementationSignature.valueParameterIsVararg, count: key.parameterTypes.count)
                    else { return nil }
                    return sema.symbols.overrideDefaultsBaseSymbol(for: candidate.symbol) ?? candidate.symbol
                })
                sema.symbols.setInheritedDefaultsOwner(
                    defaultOwners.count == 1 ? defaultOwners.first : nil,
                    for: implementation.symbol,
                    receiver: sema.types.makeNonNullable(receiverType)
                )
            }
            candidates.append(contentsOf: winners.map(\.symbol))
        }
        return candidates
    }

    private func memberFunctionLookupOwners(
        roots: [SymbolID],
        allowedOwners: Set<SymbolID>?,
        sema: SemaModule
    ) -> [(owner: SymbolID, depth: Int)] {
        var discovered: Set<SymbolID> = []
        var queue: [(owner: SymbolID, depth: Int)] = []
        for root in roots where discovered.insert(root).inserted {
            queue.append((root, 0))
        }
        var next = 0
        var owners: [(owner: SymbolID, depth: Int)] = []
        // Preserve breadth-first declaration order without removing from the
        // front of an Array or enqueuing the same owner along every diamond path.
        // The owner filter restricts candidates, not which ancestors we visit.
        while next < queue.count {
            let (owner, depth) = queue[next]
            next += 1
            if allowedOwners?.contains(owner) ?? true {
                owners.append((owner, depth))
            }
            for supertype in sema.symbols.directSupertypes(for: owner) where discovered.insert(supertype).inserted {
                queue.append((supertype, depth + 1))
            }
        }
        if let any = sema.types.anyClassSymbol,
           !discovered.contains(any),
           allowedOwners?.contains(any) ?? true
        {
            let fallbackDepth = (owners.map(\.depth).max() ?? -1) + 1
            owners.append((any, fallbackDepth))
        }
        return owners
    }

    func collectInnerClassConstructorCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        matchingInnerClass: SymbolID? = nil
    ) -> [SymbolID] {
        guard let receiverNominal = nominalSymbol(of: receiverType, types: sema.types) else {
            return []
        }
        var ownerQueue: [SymbolID] = [receiverNominal]
        var visited: Set<SymbolID> = []
        var nextOwner = 0
        while nextOwner < ownerQueue.count {
            let owner = ownerQueue[nextOwner]
            nextOwner += 1
            guard visited.insert(owner).inserted,
                  let ownerSymbol = sema.symbols.symbol(owner)
            else {
                continue
            }
            let nestedFQName = ownerSymbol.fqName + [calleeName]
            for candidate in sema.symbols.lookupAll(fqName: nestedFQName) {
                guard let sym = sema.symbols.symbol(candidate),
                      sym.kind == .class,
                      sym.flags.contains(.innerClass),
                      matchingInnerClass == nil || matchingInnerClass == candidate
                else {
                    continue
                }
                let initName = interner.intern("<init>")
                let ctorFQName = nestedFQName + [initName]
                return sema.symbols.lookupAll(fqName: ctorFQName).filter {
                    sema.symbols.symbol($0)?.kind == .constructor
                }
            }
            ownerQueue.append(contentsOf: sema.symbols.directSupertypes(for: owner))
        }
        return []
    }

    func collectInnerClassTypeAliasConstructorCandidates(
        named aliasName: InternedString,
        receiverType: TypeID,
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext,
        interner: StringInterner
    ) -> (candidates: [SymbolID], typeAliasConstructor: TypeAliasConstructorContext)? {
        let sema = ctx.sema
        var aliases = ctx.cachedScopeLookup(aliasName).filter {
            ctx.cachedSymbol($0)?.kind == .typeAlias
        }
        for candidate in ctx.scope.lookupClassifier(aliasName, matching: {
            ctx.cachedSymbol($0)?.kind == .typeAlias
        }) where !aliases.contains(candidate) {
            aliases.append(candidate)
        }
        for aliasSymbol in ctx.filterByVisibility(aliases).visible {
            let parameters = sema.symbols.typeAliasTypeParameters(for: aliasSymbol)
            let typeArgs: [TypeArg] = parameters.enumerated().map { index, parameter in
                let argument = explicitTypeArgs.indices.contains(index) && explicitTypeArgs[index] != TypeID.invalid
                    ? explicitTypeArgs[index]
                    : sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
                return .invariant(argument)
            }
            guard let expanded = expandTypeAlias(
                aliasSymbol,
                typeArgs: typeArgs,
                sema: sema,
                visited: [],
                depth: 0,
                diagnostics: sema.diagnostics
            ),
               case let .classType(classType) = sema.types.kind(of: expanded)
            else {
                continue
            }
            let classSymbol = sema.symbols.actualSymbol(for: classType.classSymbol) ?? classType.classSymbol
            guard sema.symbols.symbol(classSymbol)?.flags.contains(.innerClass) == true else {
                continue
            }
            // The alias's expanded type may carry the enclosing inner-class
            // arguments either in `enclosingTypeArgs` (type-check resolver)
            // or flattened into `args` (header-collection resolver).
            // `typeAliasConstructorSignature` reads only `args`, so keep the
            // combined argument list there (KUU-3840).
            let constructorType = sema.types.make(.classType(ClassType(
                classSymbol: classSymbol,
                args: sema.types.allTypeArguments(for: classType),
                nullability: .nonNull
            )))
            guard let outerReceiverType = innerClassOuterReceiverType(
                for: constructorType,
                receiverType: receiverType,
                sema: sema
            ) else {
                continue
            }
            let className = sema.symbols.symbol(classSymbol)?.name ?? aliasName
            let constructors = collectInnerClassConstructorCandidates(
                named: className,
                receiverType: receiverType,
                sema: sema,
                interner: interner,
                matchingInnerClass: classSymbol
            )
            guard !constructors.isEmpty else {
                continue
            }
            return (
                constructors,
                TypeAliasConstructorContext(
                    typeParameterSymbols: parameters,
                    expandedType: constructorType,
                    typeAliasSymbol: aliasSymbol,
                    innerOuterReceiverType: outerReceiverType,
                    outerTypeParameterSymbols: innerTypeAliasOuterTypeParameters(
                        of: aliasSymbol,
                        sema: sema
                    )
                )
            )
        }
        return nil
    }

    func innerTypeAliasOuterTypeParameters(of aliasSymbol: SymbolID, sema: SemaModule) -> [SymbolID] {
        let parameters = sema.symbols.typeAliasTypeParameters(for: aliasSymbol)
        guard !parameters.isEmpty else { return [] }
        let typeArgs = parameters.map { parameter in
            TypeArg.invariant(sema.types.make(.typeParam(TypeParamType(
                symbol: parameter,
                nullability: .nonNull
            ))))
        }
        guard let expanded = expandTypeAlias(
            aliasSymbol,
            typeArgs: typeArgs,
            sema: sema,
            visited: [],
            depth: 0
        ), case let .classType(innerClass) = sema.types.kind(of: expanded) else {
            return []
        }
        let enclosingCount = sema.types.enclosingTypeParameterSymbols(for: innerClass.classSymbol).count
        let enclosingArguments = Array(sema.types.allTypeArguments(for: innerClass).prefix(enclosingCount))
        return parameters.filter { parameter in
            enclosingArguments.contains { argument in
                switch argument {
                case let .invariant(type), let .out(type), let .in(type):
                    sema.types.typeContainsTypeParam(type, symbol: parameter)
                case .star:
                    false
                }
            }
        }
    }

    func innerClassOuterReceiverType(
        for innerClassType: TypeID,
        receiverType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        guard case let .classType(innerClass) = sema.types.kind(of: innerClassType),
              sema.symbols.symbol(innerClass.classSymbol)?.flags.contains(.innerClass) == true,
              let outerOwner = sema.symbols.parentSymbol(for: innerClass.classSymbol),
              let receiverSymbol = nominalSymbol(of: receiverType, types: sema.types),
              sema.types.isNominalSubtypeSymbol(receiverSymbol, of: outerOwner)
        else {
            return nil
        }
        return sema.types.makeNonNullable(receiverType)
    }

    func lookupMemberProperty(
        named calleeName: InternedString,
        receiverType: TypeID,
        receiverDeclaration: SymbolID? = nil,
        allowBackingFieldRefinement: Bool = true,
        sema: SemaModule,
        lexicalContext: TypeInferenceContext? = nil
    ) -> (symbol: SymbolID, type: TypeID)? {
        let nominalRoots = allNominalSymbols(of: receiverType, types: sema.types, symbols: sema.symbols)
        guard !nominalRoots.isEmpty else {
            return nil
        }
        let nominalRootSet = Set(nominalRoots)
        var ownerQueue: [SymbolID] = nominalRoots
        var visited: Set<SymbolID> = []
        var inheritedInterface: (owner: SymbolID, symbol: SymbolID, type: TypeID)?
        var nextOwner = 0
        while nextOwner < ownerQueue.count {
            let owner = ownerQueue[nextOwner]
            nextOwner += 1
            guard visited.insert(owner).inserted else { continue }
            guard let ownerSymbol = sema.symbols.symbol(owner) else { continue }
            let memberFQName = ownerSymbol.fqName + [calleeName]
            for candidate in sema.symbols.lookupAll(fqName: memberFQName) {
                guard let sym = sema.symbols.symbol(candidate),
                      sema.symbols.parentSymbol(for: candidate) == owner,
                      sym.kind == .property || sym.kind == .field,
                      // A `.static` member (the enum class's synthetic
                      // `entries` EnumEntries stub) is a classifier-scope
                      // member, not an instance member: it is invisible to an
                      // instance-typed receiver — the same rule that keeps
                      // companion members unreachable through `c.x`. It must
                      // not shadow an inherited interface member of the same
                      // name, which BFS finds on a later supertype owner
                      // (KUU-3891).
                      !sym.flags.contains(.static),
                      sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                      sym.visibility != .private || nominalRootSet.contains(owner),
                      let propType = sema.symbols.propertyType(for: candidate)
                else {
                    continue
                }
                if let replacement = sema.linkedPropertyCompatibilityReplacements[candidate],
                   let lexicalContext,
                   lexicalContext.filterByVisibility(lexicalContext.cachedScopeLookup(calleeName)).visible.contains(replacement)
                {
                    continue
                }
                let readType = allowBackingFieldRefinement && owner == nominalRoots.first
                    ? (propertyReadType(for: candidate, declaredType: propType, sema: sema) ?? propType)
                    : propType
                let resolvedType = contravariantMemberPropertyReadType(
                    readType, receiverType: receiverType, owner: owner, sema: sema
                ) ?? resolveMemberPropertyType(
                    readType,
                    receiverType: receiverType,
                    receiverDeclaration: receiverDeclaration,
                    ownerSymbol: owner,
                    sema: sema,
                    readDirectOutProjection: true
                )
                if let existing = inheritedInterface {
                    // Preserve class/root and same-owner lookup precedence.
                    // Only a real descendant interface override can displace
                    // a property selected on an earlier inherited branch.
                    if owner != existing.owner,
                       ownerSymbol.kind == .interface,
                       sym.flags.contains(.overrideMember),
                       sema.types.isNominalSubtypeSymbol(owner, of: existing.owner),
                       !sema.types.isNominalSubtypeSymbol(existing.owner, of: owner)
                    {
                        inheritedInterface = (owner, candidate, resolvedType)
                    }
                } else if ownerSymbol.kind == .interface && !nominalRootSet.contains(owner) {
                    inheritedInterface = (owner, candidate, resolvedType)
                } else {
                    return (candidate, resolvedType)
                }
                break
            }
            ownerQueue.append(contentsOf: memberPropertyLookupSupertypes(of: owner, sema: sema))
        }
        return inheritedInterface.map { ($0.symbol, $0.type) }
    }

    private func visitEnclosingAncestors(
        in ctx: TypeInferenceContext,
        until shouldStop: (SymbolID) -> Bool
    ) -> Bool {
        var ancestor = ctx.enclosingClassSymbol
        var seenAncestors: Set<SymbolID> = []
        while let current = ancestor, seenAncestors.insert(current).inserted {
            if shouldStop(current) { return true }
            ancestor = ctx.sema.symbols.parentSymbol(for: current)
        }
        return false
    }

    private func appendEnclosingAncestors(in ctx: TypeInferenceContext, to owners: inout [SymbolID]) {
        _ = visitEnclosingAncestors(in: ctx) { current in
            owners.append(current)
            return false
        }
    }

    func inaccessiblePrivateNestedClassifier(
        named name: InternedString,
        ctx: TypeInferenceContext
    ) -> SemanticSymbol? {
        let sema = ctx.sema
        let classifierKinds: Set<SymbolKind> = [
            .class, .interface, .object, .enumClass, .annotationClass, .typeAlias,
        ]
        var roots = ctx.implicitReceiverMemberLookupEntries().flatMap { entry in
            allNominalSymbols(of: entry.type, types: sema.types, symbols: sema.symbols)
        }
        appendEnclosingAncestors(in: ctx, to: &roots)
        var visited: Set<SymbolID> = []
        var index = 0
        while index < roots.count {
            let owner = roots[index]
            index += 1
            guard visited.insert(owner).inserted,
                  let ownerSymbol = sema.symbols.symbol(owner)
            else {
                continue
            }
            for candidate in sema.symbols.lookupAll(fqName: ownerSymbol.fqName + [name]) {
                guard let member = sema.symbols.symbol(candidate),
                      sema.symbols.parentSymbol(for: candidate) == owner,
                      member.visibility == .private,
                      classifierKinds.contains(member.kind),
                      !ctx.visibilityChecker.isAccessible(
                          member,
                          fromFile: ctx.currentFileID,
                          enclosingClass: ctx.enclosingClassSymbol
                      )
                else {
                    continue
                }
                return member
            }
            roots.append(contentsOf: sema.symbols.directSupertypes(for: owner).filter {
                sema.symbols.symbol($0)?.kind == .class
            })
        }
        return nil
    }

    func privateMemberSymbolInHierarchy(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        matching predicate: (SemanticSymbol) -> Bool = { _ in true }
    ) -> SemanticSymbol? {
        var ownerQueue = allNominalSymbols(of: receiverType, types: sema.types, symbols: sema.symbols)
        var visited: Set<SymbolID> = []
        var nextOwner = 0
        while nextOwner < ownerQueue.count {
            let owner = ownerQueue[nextOwner]
            nextOwner += 1
            guard visited.insert(owner).inserted,
                  let ownerSymbol = sema.symbols.symbol(owner)
            else {
                continue
            }
            let memberFQName = ownerSymbol.fqName + [calleeName]
            for candidate in sema.symbols.lookupAll(fqName: memberFQName) {
                guard let member = sema.symbols.symbol(candidate),
                      sema.symbols.parentSymbol(for: candidate) == owner,
                      member.visibility == .private,
                      member.kind == .function || member.kind == .property || member.kind == .field,
                      predicate(member)
                else {
                    continue
                }
                return member
            }
            ownerQueue.append(contentsOf: sema.symbols.directSupertypes(for: owner))
        }
        return nil
    }

    func inaccessiblePrivateImplicitReceiverMember(
        named name: InternedString,
        ctx: TypeInferenceContext
    ) -> SemanticSymbol? {
        var probeTypes = ctx.implicitReceiverMemberLookupEntries().map(\.type)
        var companionOwners = ctx.implicitReceiverMemberLookupEntries().flatMap { entry in
            allNominalSymbols(of: entry.type, types: ctx.sema.types, symbols: ctx.sema.symbols)
        }
        appendEnclosingAncestors(in: ctx, to: &companionOwners)
        for owner in companionOwners {
            guard let companion = ctx.sema.symbols.companionObjectSymbol(for: owner) else {
                continue
            }
            probeTypes.append(ctx.sema.types.make(.classType(ClassType(
                classSymbol: companion, args: [], nullability: .nonNull
            ))))
        }
        return inaccessiblePrivateQualifiedMember(named: name, probeReceiverTypes: probeTypes, ctx: ctx)
    }

    func companionScopeProbeTypes(
        for ownerNominalSymbol: SymbolID,
        ctx: TypeInferenceContext
    ) -> [TypeID] {
        let sema = ctx.sema
        let actualOwner = sema.symbols.actualSymbol(for: ownerNominalSymbol)
        let blockObject = sema.symbols.companionBlockObjectSymbol(
            for: ownerNominalSymbol, interner: ctx.interner
        ) ?? actualOwner.flatMap {
            sema.symbols.companionBlockObjectSymbol(for: $0, interner: ctx.interner)
        }
        let sourceCompanion = sema.symbols.companionObjectSymbol(for: ownerNominalSymbol)
            ?? actualOwner.flatMap { sema.symbols.companionObjectSymbol(for: $0) }
        return [blockObject, sourceCompanion].compactMap { $0 }.map { companion in
            sema.symbols.propertyType(for: companion) ?? sema.types.make(.classType(ClassType(
                classSymbol: companion, args: [], nullability: .nonNull
            )))
        }
    }

    func companionScopeType(
        for ownerNominalSymbol: SymbolID,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let companion = sema.symbols.companionBlockObjectSymbol(
            for: ownerNominalSymbol,
            interner: ctx.interner
        ) ?? sema.symbols.companionObjectSymbol(for: ownerNominalSymbol)
            ?? sema.symbols.actualSymbol(for: ownerNominalSymbol).flatMap {
                sema.symbols.companionBlockObjectSymbol(for: $0, interner: ctx.interner)
                    ?? sema.symbols.companionObjectSymbol(for: $0)
            }
        guard let companion else { return nil }
        return sema.symbols.propertyType(for: companion)
            ?? sema.types.make(.classType(ClassType(
                classSymbol: companion, args: [], nullability: .nonNull
            )))
    }

    func inaccessiblePrivateQualifiedMember(
        named calleeName: InternedString,
        probeReceiverTypes: [TypeID],
        ctx: TypeInferenceContext,
        matching predicate: (SemanticSymbol) -> Bool = { _ in true }
    ) -> SemanticSymbol? {
        for probeType in probeReceiverTypes {
            guard let member = privateMemberSymbolInHierarchy(
                named: calleeName,
                receiverType: probeType,
                sema: ctx.sema,
                matching: predicate
            ), !ctx.visibilityChecker.isAccessible(
                member,
                fromFile: ctx.currentFileID,
                enclosingClass: ctx.enclosingClassSymbol
            )
            else {
                continue
            }
            return member
        }
        return nil
    }

    private func memberPropertyLookupSupertypes(of owner: SymbolID, sema: SemaModule) -> [SymbolID] {
        var supertypes: [SymbolID] = []
        if let expectSymbol = sema.symbols.symbol(owner),
           expectSymbol.kind == .class,
           expectSymbol.flags.contains(.expectDeclaration),
           let actualSymbolID = sema.symbols.actualSymbol(for: owner),
           sema.symbols.symbol(actualSymbolID)?.kind == .class
        {
            supertypes.append(actualSymbolID)
        }
        supertypes.append(contentsOf: sema.symbols.directSupertypes(for: owner))
        return supertypes
    }

    func lookupMemberPropertyForWrite(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule
    ) -> MemberPropertyLookupResult? {
        guard let readResult = lookupMemberProperty(
            named: calleeName, receiverType: receiverType, sema: sema
        ) else {
            return nil
        }

        let nominalRoots = allNominalSymbols(of: receiverType, types: sema.types, symbols: sema.symbols)
        let nominalRootSet = Set(nominalRoots)
        var ownerQueue = nominalRoots
        var visited: Set<SymbolID> = []
        var candidates: [InheritedMemberPropertyCandidate] = []
        var nextOwner = 0
        while nextOwner < ownerQueue.count {
            let owner = ownerQueue[nextOwner]
            nextOwner += 1
            guard visited.insert(owner).inserted,
                  let ownerSymbol = sema.symbols.symbol(owner)
            else {
                continue
            }
            let memberFQName = ownerSymbol.fqName + [calleeName]
            for candidate in sema.symbols.lookupAll(fqName: memberFQName) {
                guard let property = sema.symbols.symbol(candidate),
                      sema.symbols.parentSymbol(for: candidate) == owner,
                      property.kind == .property || property.kind == .field,
                      !property.flags.contains(.static),
                      sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                      property.visibility != .private || nominalRootSet.contains(owner),
                      let declaredType = sema.symbols.propertyType(for: candidate)
                else {
                    continue
                }
                candidates.append(InheritedMemberPropertyCandidate(
                    symbol: candidate,
                    owner: owner,
                    declaredType: resolveMemberPropertyType(
                        declaredType,
                        receiverType: receiverType,
                        ownerSymbol: owner,
                        sema: sema
                    )
                ))
            }
            ownerQueue.append(contentsOf: memberPropertyLookupSupertypes(of: owner, sema: sema))
        }

        let pairedActualMembers = Set(candidates.compactMap { candidate -> SymbolID? in
            guard sema.symbols.symbol(candidate.symbol)?.flags.contains(.expectDeclaration) == true else {
                return nil
            }
            return sema.symbols.actualSymbol(for: candidate.symbol)
        })
        let logicalCandidates = candidates.filter { candidate in
            guard sema.symbols.symbol(candidate.symbol)?.flags.contains(.actualDeclaration) == true else {
                return true
            }
            return !pairedActualMembers.contains(candidate.symbol)
        }

        let effectiveCandidates = logicalCandidates.filter { candidate in
            !logicalCandidates.contains { other in
                other.owner != candidate.owner
                    && sema.types.isNominalSubtypeSymbol(other.owner, of: candidate.owner)
            }
        }
        let mutableCandidates = effectiveCandidates.filter {
            sema.symbols.symbol($0.symbol)?.flags.contains(.mutable) == true
        }
        let writeSymbol = mutableCandidates.first.flatMap { firstMutable -> SymbolID? in
            let hasCompatibleSetter = mutableCandidates.allSatisfy { candidate in
                sema.types.isSubtype(firstMutable.declaredType, candidate.declaredType)
                    && sema.types.isSubtype(candidate.declaredType, firstMutable.declaredType)
            } && effectiveCandidates.allSatisfy { candidate in
                sema.types.isSubtype(firstMutable.declaredType, candidate.declaredType)
            }
            return hasCompatibleSetter ? firstMutable.symbol : nil
        }
        return MemberPropertyLookupResult(
            symbol: readResult.symbol, type: readResult.type, writeSymbol: writeSymbol
        )
    }

    private func lookupStaticPropertyFromClassifierScope(
        named name: InternedString,
        startingAt nominal: SymbolID,
        sema: SemaModule
    ) -> (symbol: SymbolID, type: TypeID)? {
        var owner: SymbolID? = nominal
        var visited: Set<SymbolID> = []
        while let current = owner, visited.insert(current).inserted {
            owner = sema.symbols.parentSymbol(for: current)
            guard let ownerSymbol = sema.symbols.symbol(current) else {
                continue
            }
            for candidate in sema.symbols.lookupAll(fqName: ownerSymbol.fqName + [name]) {
                guard let sym = sema.symbols.symbol(candidate),
                      sema.symbols.parentSymbol(for: candidate) == current,
                      sym.kind == .property || sym.kind == .field,
                      sym.flags.contains(.static),
                      sym.visibility != .private,
                      let propType = sema.symbols.propertyType(for: candidate)
                else {
                    continue
                }
                let ownerType = sema.types.make(.classType(ClassType(
                    classSymbol: current,
                    args: [],
                    nullability: .nonNull
                )))
                return (
                    candidate,
                    resolveMemberPropertyType(
                        propertyReadType(for: candidate, declaredType: propType, sema: sema) ?? propType,
                        receiverType: ownerType,
                        ownerSymbol: current,
                        sema: sema
                    )
                )
            }
        }
        return nil
    }

    func lookupStaticPropertyInClassScope(
        named name: InternedString,
        receiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> (symbol: SymbolID, type: TypeID)? {
        let sema = ctx.sema
        guard let receiverNominal = nominalSymbol(of: receiverType, types: sema.types) else {
            return nil
        }
        guard visitEnclosingAncestors(in: ctx, until: { $0 == receiverNominal }) else {
            return nil
        }
        return lookupStaticPropertyFromClassifierScope(
            named: name, startingAt: receiverNominal, sema: sema
        )
    }

    func lookupStaticPropertyInEnclosingClassScope(
        named name: InternedString,
        ctx: TypeInferenceContext
    ) -> (symbol: SymbolID, type: TypeID)? {
        guard let enclosing = ctx.enclosingClassSymbol else {
            return nil
        }
        return lookupStaticPropertyFromClassifierScope(
            named: name, startingAt: enclosing, sema: ctx.sema
        )
    }

    func propertyReadType(
        for property: SymbolID,
        declaredType: TypeID? = nil,
        sema: SemaModule
    ) -> TypeID? {
        guard let propertySymbol = sema.symbols.symbol(property),
              propertySymbol.kind == .property,
              !propertySymbol.flags.contains(.mutable),
              !propertySymbol.flags.contains(.openType),
              !propertySymbol.flags.contains(.abstractType),
              !propertySymbol.flags.contains(.importedLibrary),
              !sema.symbols.propertyHasCustomGetter(for: property),
              let declaredType = declaredType ?? sema.symbols.propertyType(for: property)
        else {
            return declaredType
        }
        guard let backingField = sema.symbols.backingFieldSymbol(for: property),
              let backingFieldType = sema.symbols.propertyType(for: backingField),
              sema.types.isSubtype(backingFieldType, declaredType)
        else {
            return declaredType
        }
        return backingFieldType
    }

    func lookupEnumEntryMemberProperty(
        named calleeName: InternedString,
        entrySymbol: SymbolID,
        receiverType: TypeID,
        sema: SemaModule
    ) -> (symbol: SymbolID, type: TypeID)? {
        guard let entryInfo = sema.symbols.symbol(entrySymbol),
              entryInfo.kind == .field,
              let enumOwner = sema.symbols.parentSymbol(for: entrySymbol),
              sema.symbols.symbol(enumOwner)?.kind == .enumClass
        else {
            return nil
        }
        for candidate in sema.symbols.lookupAll(fqName: entryInfo.fqName + [calleeName]) {
            guard sema.symbols.parentSymbol(for: candidate) == entrySymbol,
                  let candidateInfo = sema.symbols.symbol(candidate),
                  candidateInfo.kind == .property || candidateInfo.kind == .field,
                  let propertyType = sema.symbols.propertyType(for: candidate)
            else {
                continue
            }
            return (
                candidate,
                resolveMemberPropertyType(
                    propertyType,
                    receiverType: receiverType,
                    ownerSymbol: enumOwner,
                    sema: sema
                )
            )
        }
        return nil
    }

    func resolveMemberPropertyType(
        _ propertyType: TypeID,
        receiverType: TypeID,
        receiverDeclaration: SymbolID? = nil,
        ownerSymbol: SymbolID,
        sema: SemaModule,
        readDirectOutProjection: Bool = false
    ) -> TypeID {
        let nonNullReceiver = nominalReceiverThroughTypeParameterBounds(
            sema.types.nominalKClassReceiverType(receiverType) ?? receiverType,
            ownerSymbol: ownerSymbol,
            sema: sema
        )
        guard case let .classType(classType) = sema.types.kind(of: nonNullReceiver),
              sema.types.isNominalSubtypeSymbol(classType.classSymbol, of: ownerSymbol)
        else {
            return propertyType
        }

        guard let ownerTypeArgs = sema.types.liftedNominalSupertypeArgs(
            from: classType,
            to: ownerSymbol
        ) else {
            return propertyType
        }

        let ownerTypeParamSymbols = sema.types.allTypeParameterSymbols(for: ownerSymbol)
        guard !ownerTypeParamSymbols.isEmpty else {
            return propertyType
        }

        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(ownerTypeParamSymbols)
        var substitution: [TypeVarID: TypeID] = [:]
        for (index, typeParamSymbol) in ownerTypeParamSymbols.enumerated() {
            guard index < ownerTypeArgs.count,
                  let typeVar = typeVarBySymbol[typeParamSymbol]
            else {
                continue
            }
            let origin = CapturedTypeOrigin(
                receiverType: nonNullReceiver,
                receiverDeclaration: receiverDeclaration,
                parameter: typeParamSymbol,
                argumentIndex: index
            )
            switch ownerTypeArgs[index] {
            case let .invariant(inner):
                substitution[typeVar] = inner
            case let .out(inner):
                // An ordinary direct read exposes the projected upper type.
                // Keep the capture for nested carriers and write/callable
                // authority; scoped callback receivers are invariant here.
                if readDirectOutProjection,
                   case let .typeParam(readParameter) = sema.types.kind(of: propertyType),
                   readParameter.symbol == typeParamSymbol, readParameter.capture == nil {
                    substitution[typeVar] = inner
                } else {
                    substitution[typeVar] = sema.types.makeCapturedType(
                        parameter: typeParamSymbol, lower: sema.types.nothingType, upper: inner,
                        writeForbidden: true, origin: origin
                    )
                }
            case let .in(inner):
                let bounds = sema.types.declaredUpperBounds(for: typeParamSymbol)
                substitution[typeVar] = sema.types.makeCapturedType(
                    parameter: typeParamSymbol, lower: inner,
                    upper: sema.types.effectiveUpperBound(of: bounds), origin: origin
                )
            case .star:
                substitution[typeVar] = sema.types.capturedTypeForStarProjection(
                    parameter: typeParamSymbol,
                    ownerTypeParameters: ownerTypeParamSymbols,
                    owner: ownerSymbol, argumentIndex: index,
                    origin: origin
                )
            }
        }

        guard !substitution.isEmpty else {
            return propertyType
        }
        return sema.types.substituteTypeParameters(
            in: propertyType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    private func nominalReceiverThroughTypeParameterBounds(
        _ receiverType: TypeID,
        ownerSymbol: SymbolID,
        sema: SemaModule
    ) -> TypeID {
        func nominalSubtypeOfOwner(in start: TypeID) -> TypeID? {
            var current = sema.types.makeNonNullable(
                sema.types.capturedReadableUpperBound(of: start)
            )
            var visited: Set<SymbolID> = []
            while case let .typeParam(parameter) = sema.types.kind(of: current),
                  visited.insert(parameter.symbol).inserted
            {
                var next: TypeID?
                for bound in sema.types.declaredUpperBounds(for: parameter.symbol) {
                    let candidate = sema.types.makeNonNullable(
                        sema.types.capturedReadableUpperBound(of: bound)
                    )
                    switch sema.types.kind(of: candidate) {
                    case let .classType(classType)
                        where sema.types.isNominalSubtypeSymbol(classType.classSymbol, of: ownerSymbol):
                        return candidate
                    case .typeParam:
                        next = next ?? candidate
                    default:
                        continue
                    }
                }
                guard let next else { break }
                current = next
            }
            guard case let .classType(classType) = sema.types.kind(of: current),
                  sema.types.isNominalSubtypeSymbol(classType.classSymbol, of: ownerSymbol)
            else {
                return nil
            }
            return current
        }

        let nonNullReceiver = sema.types.makeNonNullable(
            sema.types.capturedReadableUpperBound(of: receiverType)
        )
        if case let .intersection(parts) = sema.types.kind(of: nonNullReceiver) {
            var conjuncts: [(type: TypeID, symbol: SymbolID)] = []
            for part in parts {
                guard let partReceiver = nominalSubtypeOfOwner(in: part),
                      case let .classType(classType) = sema.types.kind(of: partReceiver)
                else {
                    continue
                }
                conjuncts.append((partReceiver, classType.classSymbol))
            }
            if let mostDerived = conjuncts.first(where: { conjunct in
                conjuncts.allSatisfy { other in
                    other.symbol == conjunct.symbol
                        || sema.types.isNominalSubtypeSymbol(conjunct.symbol, of: other.symbol)
                }
            }) {
                return mostDerived.type
            }
            return conjuncts.last?.type ?? nonNullReceiver
        }
        return nominalSubtypeOfOwner(in: receiverType) ?? nonNullReceiver
    }
}
