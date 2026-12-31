/// Method binders are alpha-equivalent, but their upper bounds are part of
/// overload/override identity. Class binders must be specialized first.
func methodTypeParameterBounds(_ signature: FunctionSignature, types: TypeSystem) -> [[TypeID]] {
    let symbols = signature.typeParameterSymbols
    guard !symbols.isEmpty else { return [] }

    func encode(_ bound: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: bound.rawValue))
    }

    var words: [UInt64] = []
    for (index, symbol) in symbols.enumerated() {
        let declared = index < signature.typeParameterUpperBoundsList.count
            ? signature.typeParameterUpperBoundsList[index] : []
        let stored = types.symbolTable?.typeParameterUpperBounds(for: symbol) ?? []
        words.append(UInt64(declared.count))
        words.append(UInt64(stored.count))
        words.append(contentsOf: declared.lazy.map(encode))
        words.append(contentsOf: stored.lazy.map(encode))
    }

    let input = MethodTypeParameterBoundsInput(
        words: words,
        binderCount: UInt64(symbols.count),
        classBinderCount: UInt64(signature.classTypeParameterCount),
        defaultBound: encode(types.nullableAnyType)
    )
    guard let result = LeanParser.runScan(input), result.valid else {
        preconditionFailure("Lean method type parameter bounds did not return a valid result")
    }

    var bounds: [[TypeID]] = []
    var cursor = result.bounds.startIndex
    while cursor < result.bounds.endIndex {
        let start = cursor + 1
        let count = Int(result.bounds[cursor])
        precondition(count > 0 && count <= result.bounds.endIndex - start)
        cursor = start + count
        bounds.append(result.bounds[start..<cursor].map { TypeID(rawValue: Int32(bitPattern: UInt32($0))) })
    }
    return bounds
}

func alphaAlignedMethodType(
    _ type: TypeID,
    sourceParameters: [SymbolID],
    targetParameters: [SymbolID],
    types: TypeSystem
) -> TypeID {
    guard !sourceParameters.isEmpty else { return type }
    let variables = types.makeTypeVarBySymbol(sourceParameters)
    var substitution: [TypeVarID: TypeID] = [:]
    for (source, target) in zip(sourceParameters, targetParameters) {
        guard let variable = variables[source] else { continue }
        substitution[variable] = types.make(.typeParam(TypeParamType(symbol: target, nullability: .nonNull)))
    }
    return types.substituteTypeParameters(in: type, substitution: substitution, typeVarBySymbol: variables)
}

func specializeMethodOwnerType(
    _ type: TypeID,
    owner: SymbolID?,
    instanceOwner: SymbolID,
    types: TypeSystem
) -> TypeID {
    guard let owner, !types.nominalTypeParameterSymbols(for: owner).isEmpty else { return type }
    let instanceArgs = types.nominalTypeParameterSymbols(for: instanceOwner).map {
        TypeArg.invariant(types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
    }
    guard let ownerArgs = types.liftedNominalSupertypeArgs(from: instanceOwner, childArgs: instanceArgs, to: owner)
    else { return type }
    return types.substituteNominalTypeParameters(in: type, owner: owner, ownerArgs: ownerArgs)
}

func methodUpperBoundsMatch(
    source: FunctionSignature,
    target: FunctionSignature,
    sourceOwner: SymbolID?,
    targetOwner: SymbolID,
    instanceOwner: SymbolID? = nil,
    types: TypeSystem
) -> Bool {
    let sourceParameters = Array(source.typeParameterSymbols.dropFirst(source.classTypeParameterCount))
    let targetParameters = Array(target.typeParameterSymbols.dropFirst(target.classTypeParameterCount))
    guard sourceParameters.count == targetParameters.count else { return false }
    guard !sourceParameters.isEmpty else { return true }
    let instanceOwner = instanceOwner ?? targetOwner
    let sourceBounds = methodTypeParameterBounds(source, types: types).map { bounds in
        alignedMethodParameterTypes(
            bounds, sourceParameters: sourceParameters, targetParameters: targetParameters,
            sourceOwner: sourceOwner, instanceOwner: instanceOwner, types: types
        )
    }
    let targetBounds = methodTypeParameterBounds(target, types: types).map { bounds in
        bounds.map { specializeMethodOwnerType($0, owner: targetOwner, instanceOwner: instanceOwner, types: types) }
    }
    return methodUpperBoundSetsMatch(sourceBounds, targetBounds, types: types)
}

/// Compare each binder's bound set without depending on declaration order,
/// duplicate spellings, or redundant use-site variance.
func methodUpperBoundSetsMatch(_ source: [[TypeID]], _ target: [[TypeID]], types: TypeSystem) -> Bool {
    guard source.count == target.count else { return false }
    func equivalent(_ lhs: TypeID, _ rhs: TypeID) -> Bool {
        methodIdentityTypesMatch(lhs, rhs, types: types, allowTypeParameterWildcards: false)
    }
    var equivalentPairs: [(UInt64, UInt64)] = []
    for (left, right) in zip(source, target) {
        for lhs in left {
            for rhs in right where equivalent(lhs, rhs) {
                equivalentPairs.append((UInt64(bitPattern: Int64(lhs.rawValue)), UInt64(bitPattern: Int64(rhs.rawValue))))
            }
        }
        for rhs in right {
            for lhs in left where equivalent(rhs, lhs) {
                equivalentPairs.append((UInt64(bitPattern: Int64(rhs.rawValue)), UInt64(bitPattern: Int64(lhs.rawValue))))
            }
        }
    }
    return LeanMethodUpperBoundSetPlanner.matchSets(
        source.map { $0.map { UInt64(bitPattern: Int64($0.rawValue)) } },
        target.map { $0.map { UInt64(bitPattern: Int64($0.rawValue)) } },
        equivalentPairs: equivalentPairs
    )
}

func alignedMethodParameterTypes(
    source: FunctionSignature,
    target: FunctionSignature,
    sourceOwner: SymbolID?,
    instanceOwner: SymbolID,
    types: TypeSystem,
    parameterTypes: [TypeID]? = nil
) -> [TypeID] {
    let sourceParameters = Array(source.typeParameterSymbols.dropFirst(source.classTypeParameterCount))
    let targetParameters = Array(target.typeParameterSymbols.dropFirst(target.classTypeParameterCount))
    return alignedMethodParameterTypes(
        parameterTypes ?? source.parameterTypes, sourceParameters: sourceParameters, targetParameters: targetParameters,
        sourceOwner: sourceOwner, instanceOwner: instanceOwner, types: types
    )
}

private func alignedMethodParameterTypes(
    _ parameterTypes: [TypeID],
    sourceParameters: [SymbolID],
    targetParameters: [SymbolID],
    sourceOwner: SymbolID?,
    instanceOwner: SymbolID,
    types: TypeSystem
) -> [TypeID] {
    parameterTypes.map {
        let specialized = specializeMethodOwnerType($0, owner: sourceOwner, instanceOwner: instanceOwner, types: types)
        return alphaAlignedMethodType(specialized, sourceParameters: sourceParameters,
                                      targetParameters: targetParameters, types: types)
    }
}

func methodIdentityParameterTypesMatch(
    candidateParameterTypes: [TypeID],
    interfaceParameterTypes: [TypeID],
    types: TypeSystem,
    allowTypeParameterWildcards: Bool = false,
    allowJavaCollectionMutability: Bool = false
) -> Bool {
    guard candidateParameterTypes.count == interfaceParameterTypes.count else { return false }
    return zip(candidateParameterTypes, interfaceParameterTypes).allSatisfy { candidate, inherited in
        let comparison = allowJavaCollectionMutability
            ? mappedJavaCollectionParameter(inherited, matching: candidate, types: types)
            : inherited
        return methodIdentityTypesMatch(candidate, comparison, types: types, allowTypeParameterWildcards: allowTypeParameterWildcards)
    }
}

/// Java collection parameters permit either Kotlin view of the same JVM
/// interface. Compare against the child's view while retaining the arguments.
private func mappedJavaCollectionParameter(_ inherited: TypeID, matching candidate: TypeID, types: TypeSystem) -> TypeID {
    guard let symbols = types.symbolTable,
          case let .classType(parent) = types.kind(of: inherited), parent.nullability == .platformType,
          case let .classType(child) = types.kind(of: candidate),
          symbols.jvmMutableCollectionViews[parent.classSymbol] == child.classSymbol
    else { return inherited }
    return types.make(.classType(ClassType(classSymbol: child.classSymbol, args: parent.args, nullability: parent.nullability)))
}

private func methodIdentityTypesMatch(
    _ candidate: TypeID, _ interface: TypeID, types: TypeSystem, allowTypeParameterWildcards: Bool
) -> Bool {
    if candidate == interface { return true }
    return LeanMethodIdentity.matches(
        candidate, interface, types: types, allowTypeParameterWildcards: allowTypeParameterWildcards
    )
}


/// A compiler fallback and a source-linked sibling sharing a runtime entry
/// are not necessarily duplicate declarations. Compare their actual generic
/// extension shapes after alpha-aligning the function binders, not their
/// erased nominal names. Stay conservative outside this exact linked shape.
func areDistinctLinkedGenericExtensionOverloads(
    fallback: SymbolID, ordinary: SymbolID, symbols: SymbolTable, types: TypeSystem,
    sourceManager: SourceManager?
) -> Bool {
    guard fallback != ordinary,
          let fallbackDecl = symbols.symbol(fallback), fallbackDecl.kind == .function,
          fallbackDecl.flags.contains(.synthetic), !symbols.isSourceBackedSymbol(fallback),
          let ordinaryDecl = symbols.symbol(ordinary), ordinaryDecl.kind == .function,
          symbols.isSourceBackedSymbol(ordinary), !symbols.isSyntheticStubSymbol(ordinary),
          hasStdlibExtensionDeclarationAuthority(ordinary, declaration: ordinaryDecl,
              symbols: symbols, sourceManager: sourceManager),
          fallbackDecl.fqName == ordinaryDecl.fqName,
          fallbackDecl.flags.contains(.operatorFunction) == ordinaryDecl.flags.contains(.operatorFunction),
          let link = symbols.externalLinkName(for: fallback), !link.isEmpty,
          symbols.externalLinkName(for: ordinary) == link,
          let left = symbols.functionSignature(for: fallback),
          let right = symbols.functionSignature(for: ordinary),
          left.classTypeParameterCount == 0, right.classTypeParameterCount == 0,
          !left.typeParameterSymbols.isEmpty,
          left.typeParameterSymbols.count == right.typeParameterSymbols.count,
          let leftReceiver = left.receiverType, let rightReceiver = right.receiverType,
          left.parameterTypes.count == right.parameterTypes.count,
          left.contextReceiverTypes.isEmpty, right.contextReceiverTypes.isEmpty,
          left.contextParameterTypes.isEmpty, right.contextParameterTypes.isEmpty,
          left.reifiedTypeParameterIndices.isEmpty, right.reifiedTypeParameterIndices.isEmpty,
          !left.isSuspend, !right.isSuspend, left.canThrow == right.canThrow,
          left.valueParameterHasDefaultValues == right.valueParameterHasDefaultValues,
          left.valueParameterIsVararg == right.valueParameterIsVararg
    else { return false }
    func aligned(_ type: TypeID) -> TypeID {
        alphaAlignedMethodType(type, sourceParameters: right.typeParameterSymbols,
                               targetParameters: left.typeParameterSymbols, types: types)
    }
    guard leftReceiver == aligned(rightReceiver), left.returnType == aligned(right.returnType) else { return false }
    let rightParameters = right.parameterTypes.map(aligned)
    if left.parameterTypes != rightParameters {
        // Only fixed non-null primitive argument differences are proven
        // distinct here; do not guess about projected/generic parameters.
        return zip(left.parameterTypes, rightParameters).allSatisfy { lhs, rhs in
            if lhs == rhs { return true }
            guard case .primitive(_, .nonNull) = types.kind(of: lhs),
                  case .primitive(_, .nonNull) = types.kind(of: rhs) else { return false }
            return true
        }
    }
    let leftBounds = methodTypeParameterBounds(left, types: types)
    let rightBounds = methodTypeParameterBounds(right, types: types).map { $0.map(aligned) }
    return !methodUpperBoundSetsMatch(leftBounds, rightBounds, types: types)
}

/// Only treat a linked fallback as a distinct source overload when every
/// ordinary same-name candidate can be proven distinct. A true source twin
/// must still shadow it and retain the duplicate-registration diagnostic.
func hasOnlyDistinctLinkedGenericExtensionOverloads(
    _ fallback: SymbolID, symbols: SymbolTable, types: TypeSystem,
    sourceManager: SourceManager?
) -> Bool {
    guard let declaration = symbols.symbol(fallback), declaration.kind == .function,
          declaration.flags.contains(.synthetic), !symbols.isSourceBackedSymbol(fallback),
          symbols.externalLinkName(for: fallback)?.isEmpty == false,
          let signature = symbols.functionSignature(for: fallback),
          signature.receiverType != nil, !signature.typeParameterSymbols.isEmpty
    else { return false }
    let ordinary = symbols.lookupAll(fqName: declaration.fqName).filter { id in
        id != fallback && symbols.symbol(id)?.kind == .function
            && symbols.isSourceBackedSymbol(id) && !symbols.isSyntheticStubSymbol(id)
    }
    return !ordinary.isEmpty && ordinary.allSatisfy {
        areDistinctLinkedGenericExtensionOverloads(fallback: fallback, ordinary: $0, symbols: symbols, types: types, sourceManager: sourceManager)
    }
}


/// Only genuine authored or imported stdlib declarations can establish the
/// authority of a linked compiler fallback. Reserved annotations on a rejected
/// project declaration are not a trust boundary.
private func hasStdlibExtensionDeclarationAuthority(
    _ id: SymbolID, declaration: SemanticSymbol, symbols: SymbolTable, sourceManager: SourceManager?
) -> Bool {
    symbols.isImportedStdlibSymbol(id) ||
        (!declaration.flags.contains(.importedLibrary) && declaration.declSite.map {
            sourceManager?.hasBundledDeclarationAuthority(for: $0.start.file) == true
        } == true)
}

/// Explicit imports require exact post-header fallback provenance or a
/// trusted linked sibling, and every visible ordinary peer to be distinct. The bundled overlap warning only compares
/// trusted stdlib declarations: an unrelated project symbol cannot establish
/// or erase bundled ownership. Neither changes default-import precedence.
enum LinkedConcreteOperatorDistinctnessUse {
    case explicitWildcard, bundledOverlapWarning
}

func hasOnlyDistinctLinkedConcreteOperatorOverloads(
    _ fallback: SymbolID, symbols: SymbolTable, types: TypeSystem, sourceManager: SourceManager?,
    use: LinkedConcreteOperatorDistinctnessUse = .explicitWildcard
) -> Bool {
    guard let declaration = symbols.symbol(fallback), declaration.kind == .function,
          declaration.flags.contains(.synthetic), declaration.flags.contains(.operatorFunction),
          !symbols.isSourceBackedSymbol(fallback),
          let link = symbols.externalLinkName(for: fallback), !link.isEmpty,
          let left = symbols.functionSignature(for: fallback),
          left.typeParameterSymbols.isEmpty, left.classTypeParameterCount == 0,
          let leftReceiver = left.receiverType,
          left.contextReceiverTypes.isEmpty, left.contextParameterTypes.isEmpty,
          !left.isSuspend, !left.valueParameterHasDefaultValues.contains(true),
          !left.valueParameterIsVararg.contains(true)
    else { return false }
    let ordinary = symbols.lookupAll(fqName: declaration.fqName).filter { id in
        id != fallback && symbols.symbol(id)?.kind == .function
            && symbols.isSourceBackedSymbol(id) && !symbols.isSyntheticStubSymbol(id)
    }
    let bundled = ordinary.filter { id in
        guard let peer = symbols.symbol(id) else { return false }
        return hasStdlibExtensionDeclarationAuthority(id, declaration: peer, symbols: symbols, sourceManager: sourceManager)
    }
    guard !bundled.isEmpty else { return false }
    if use == .explicitWildcard {
        // Exact post-header registration establishes compiler provenance even
        // if every width of this runtime link is absent from a partial
        // artifact. Earlier/unproven fallbacks still require a linked sibling.
        guard bundled.count == ordinary.count,
              declaration.flags.contains(.postHeaderLinkedConcreteOperatorFallback)
                || bundled.contains(where: { symbols.externalLinkName(for: $0) == link }) else { return false }
    }
    return bundled.allSatisfy { id in
        guard let peer = symbols.symbol(id), peer.flags.contains(.operatorFunction),
              let right = symbols.functionSignature(for: id), let rightReceiver = right.receiverType,
              right.classTypeParameterCount == 0, right.contextReceiverTypes.isEmpty,
              right.contextParameterTypes.isEmpty, !right.isSuspend,
              !right.valueParameterHasDefaultValues.contains(true), !right.valueParameterIsVararg.contains(true),
              left.parameterTypes.count == right.parameterTypes.count
        else { return false }
        if types.areDistinctConcreteInvariantExtensionReceivers(leftReceiver, rightReceiver)
            || types.haveDistinctInvariantReceiverArgumentNominals(leftReceiver, rightReceiver) {
            return true
        }
        if isConcreteNullableOperatorShapeSpecialization(fallback: left, ordinary: right, types: types) {
            return true
        }
        guard leftReceiver == rightReceiver, left.returnType == right.returnType,
              right.typeParameterSymbols.isEmpty, left.parameterTypes != right.parameterTypes
        else { return false }
        return zip(left.parameterTypes, right.parameterTypes).allSatisfy { lhs, rhs in
            if lhs == rhs { return true }
            guard case .primitive(_, .nonNull) = types.kind(of: lhs),
                  case .primitive(_, .nonNull) = types.kind(of: rhs) else { return false }
            return true
        }
    }
}


/// Exact pairwise proof for source shadowing. Do not scan the entire
/// overload family again for every candidate in the scope lookup.
func areDistinctLinkedConcreteNullableOperatorOverloads(
    fallback: SemanticSymbol, fallbackSignature: FunctionSignature,
    ordinary: SemanticSymbol, ordinarySignature: FunctionSignature,
    symbols: SymbolTable, types: TypeSystem, sourceManager: SourceManager?
) -> Bool {
    guard fallback.id != ordinary.id, fallback.kind == .function, ordinary.kind == .function,
          fallback.flags.contains(.synthetic), fallback.flags.contains(.operatorFunction),
          fallback.declSite == nil, !fallback.flags.contains(.importedLibrary),
          ordinary.flags.contains(.operatorFunction), ordinary.fqName == fallback.fqName,
          isConcreteNullableOperatorShapeSpecialization(fallback: fallbackSignature, ordinary: ordinarySignature, types: types),
          symbols.externalLinkName(for: fallback.id)?.isEmpty == false,
          symbols.isSourceBackedSymbol(ordinary.id), !symbols.isSyntheticStubSymbol(ordinary.id)
    else { return false }
    return hasStdlibExtensionDeclarationAuthority(ordinary.id, declaration: ordinary,
        symbols: symbols, sourceManager: sourceManager)
}

/// Nullable and non-null receiver-return operators are distinct overload
/// identities, even though their applicability overlaps for non-null callers.
/// Keep the proof confined to actual fixed primitive index shape.
private func isConcreteNullableOperatorShapeSpecialization(
    fallback left: FunctionSignature, ordinary right: FunctionSignature, types: TypeSystem
) -> Bool {
    guard left.typeParameterSymbols.isEmpty, right.typeParameterSymbols.isEmpty,
          left.classTypeParameterCount == 0, right.classTypeParameterCount == 0,
          left.contextReceiverTypes.isEmpty, right.contextReceiverTypes.isEmpty,
          left.contextParameterTypes.isEmpty, right.contextParameterTypes.isEmpty,
          !left.isSuspend, !right.isSuspend,
          !left.valueParameterHasDefaultValues.contains(true), !right.valueParameterHasDefaultValues.contains(true),
          !left.valueParameterIsVararg.contains(true), !right.valueParameterIsVararg.contains(true),
          let leftReceiver = left.receiverType, let rightReceiver = right.receiverType,
          left.returnType == leftReceiver, right.returnType == rightReceiver,
          left.parameterTypes.count == 1, right.parameterTypes.count == 1,
          case .primitive(_, .nonNull) = types.kind(of: left.parameterTypes[0]),
          case .primitive(_, .nonNull) = types.kind(of: right.parameterTypes[0])
    else { return false }
    return types.isConcreteNullableReceiverSpecialization(fallback: leftReceiver, ordinary: rightReceiver)
}
