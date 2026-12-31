// An exact, conservative source-ownership key for a linked non-generic,
// concrete extension. Unlike a BundledMemberKey, it keeps every
// concrete receiver type argument, named parameter, operator flag and result. Unqualified names,
// projections, aliases expressed with different spelling, and other type
// forms are intentionally not guessed at in this early source index.
struct BundledLinkedNominalType: Hashable, Sendable {
    enum Projection: Hashable, Sendable {
        case invariant, out, `in`
    }

    let fqName: [InternedString]
    let arguments: [BundledLinkedNominalType]
    let argumentProjections: [Projection]
    let nullable: Bool

    init(_ fqName: [InternedString], arguments: [BundledLinkedNominalType] = [],
         argumentProjections: [Projection]? = nil, nullable: Bool = false) {
        self.fqName = fqName
        self.arguments = arguments
        self.argumentProjections = argumentProjections ?? Array(repeating: .invariant, count: arguments.count)
        precondition(self.argumentProjections.count == arguments.count)
        self.nullable = nullable
    }

    init?(fullyQualified ref: TypeRefID, ast: ASTModule, allowProjections: Bool = false) {
        guard let named = ast.arena.typeRef(ref)?.namedType,
              named.path.count >= 2,
              named.segments.dropLast().allSatisfy({ $0.args.isEmpty }) else {
            return nil
        }
        var arguments: [BundledLinkedNominalType] = []
        var projections: [Projection] = []
        for argument in named.args {
            let argumentRef: TypeRefID
            let projection: Projection
            switch argument {
            case let .invariant(ref): (argumentRef, projection) = (ref, .invariant)
            case let .out(ref) where allowProjections: (argumentRef, projection) = (ref, .out)
            case let .in(ref) where allowProjections: (argumentRef, projection) = (ref, .in)
            default: return nil
            }
            guard let type = BundledLinkedNominalType(fullyQualified: argumentRef, ast: ast, allowProjections: allowProjections) else {
                return nil
            }
            arguments.append(type)
            projections.append(projection)
        }
        self.init(named.path, arguments: arguments, argumentProjections: projections, nullable: named.nullable)
    }
}

struct BundledLinkedExtensionParameter: Hashable, Sendable {
    let name: InternedString
    let type: BundledLinkedNominalType
}

struct BundledLinkedConcreteExtensionSignature: Hashable, Sendable {
    let packageFQName: [InternedString]
    let name: InternedString
    let receiver: BundledLinkedNominalType
    let parameters: [BundledLinkedExtensionParameter]
    let isOperator: Bool
    let result: BundledLinkedNominalType
    let link: String

    init(
        packageFQName: [InternedString],
        name: InternedString,
        receiver: BundledLinkedNominalType,
        parameters: [BundledLinkedExtensionParameter] = [],
        isOperator: Bool = false,
        result: BundledLinkedNominalType,
        link: String
    ) {
        self.packageFQName = packageFQName
        self.name = name
        self.receiver = receiver
        self.parameters = parameters
        self.isOperator = isOperator
        self.result = result
        self.link = link
    }

    init?(declaration: DeclID, packageFQName: [InternedString], ast: ASTModule) {
        guard case let .funDecl(function)? = ast.arena.decl(declaration),
              function.modifiers.contains(.external), function.modifiers.contains(.public),
              let receiverRef = function.receiverType,
              let receiver = BundledLinkedNominalType(fullyQualified: receiverRef, ast: ast),
              let shape = BundledLinkedConcreteFunctionShape(function: function, ast: ast) else {
            return nil
        }
        self.init(packageFQName: packageFQName, name: function.name,
                  receiver: receiver, parameters: shape.parameters,
                  isOperator: function.modifiers.contains(.operator), result: shape.result, link: shape.link)
    }
}

private struct BundledLinkedConcreteFunctionShape {
    let parameters: [BundledLinkedExtensionParameter]
    let result: BundledLinkedNominalType
    let link: String

    init?(function: FunDecl, ast: ASTModule, allowProjections: Bool = false) {
        guard function.modifiers.contains(.external),
              function.modifiers.contains(.public),
              function.body == .unit,
              function.typeParams.isEmpty,
              function.contextReceivers.isEmpty,
              !function.isSuspend, !function.isInline,
              let resultRef = function.returnType,
              let result = BundledLinkedNominalType(fullyQualified: resultRef, ast: ast, allowProjections: allowProjections),
              function.annotations.count == 1,
              let annotation = function.annotations.first(where: {
                  $0.name == "kotlin.internal.KsSymbolName"
              }),
              annotation.arguments.count == 1,
              let argument = annotation.arguments.first else {
            return nil
        }
        let link = DataFlowSemaPhase.annotationStringArgumentValue(argument)
        guard !link.isEmpty else { return nil }
        var parameters: [BundledLinkedExtensionParameter] = []
        for parameter in function.valueParams {
            guard !parameter.hasDefaultValue, !parameter.isVararg,
                  !parameter.isCrossinline, !parameter.isNoinline,
                  parameter.annotations.isEmpty,
                  let typeRef = parameter.type,
                  let type = BundledLinkedNominalType(fullyQualified: typeRef, ast: ast, allowProjections: allowProjections) else {
                return nil
            }
            parameters.append(BundledLinkedExtensionParameter(name: parameter.name, type: type))
        }
        self.parameters = parameters
        self.result = result
        self.link = link
    }
}

// Unlike owner/name/arity, this key distinguishes same-arity overloads even
// when both link to the same runtime bridge. Preserve written virtual modifiers
// and use-site projections; do not infer aliases, implicit imports, or slots.
struct BundledLinkedConcreteMemberSignature: Hashable, Sendable {
    let ownerFQName: [InternedString]
    let name: InternedString
    let parameters: [BundledLinkedExtensionParameter]
    let isOpen: Bool
    let isOverride: Bool
    let isFinal: Bool
    let isOperator: Bool
    let isInfix: Bool
    let result: BundledLinkedNominalType
    let link: String

    init(ownerFQName: [InternedString], name: InternedString,
         parameters: [BundledLinkedExtensionParameter] = [], isOpen: Bool = false,
         isOverride: Bool = false, isFinal: Bool = false, isOperator: Bool = false,
         isInfix: Bool = false, result: BundledLinkedNominalType, link: String) {
        self.ownerFQName = ownerFQName
        self.name = name
        self.parameters = parameters
        self.isOpen = isOpen
        self.isOverride = isOverride
        self.isFinal = isFinal
        self.isOperator = isOperator
        self.isInfix = isInfix
        self.result = result
        self.link = link
    }

    init?(declaration: DeclID, ownerFQName: [InternedString], ast: ASTModule) {
        guard case let .funDecl(function)? = ast.arena.decl(declaration),
              function.receiverType == nil, !function.isTailrec,
              function.whereClauseRange == nil,
              function.modifiers.intersection([.private, .protected, .internal, .abstract, .expect, .actual, .tailrec]).isEmpty,
              let shape = BundledLinkedConcreteFunctionShape(function: function, ast: ast, allowProjections: true) else {
            return nil
        }
        self.init(ownerFQName: ownerFQName, name: function.name, parameters: shape.parameters,
                  isOpen: function.modifiers.contains(.open),
                  isOverride: function.modifiers.contains(.override),
                  isFinal: function.modifiers.contains(.final),
                  isOperator: function.modifiers.contains(.operator),
                  isInfix: function.modifiers.contains(.infix), result: shape.result, link: shape.link)
    }
}

extension BundledDeclarationIndex {
    /// The source AST key is exact for its supported fully-qualified shape.
    /// Imported records are matched against materialized semantic signatures
    /// instead of the lossy precomputed owner/name/arity table.
    func containsLinkedConcreteExtension(
        _ signature: BundledLinkedConcreteExtensionSignature,
        receiverType: TypeID,
        parameterTypes: [TypeID] = [],
        resultType: TypeID,
        canThrow: Bool,
        symbols: SymbolTable,
        sourceManager: SourceManager? = nil
    ) -> Bool {
        // Before header collection the conservative AST key is all we have.
        // After headers, use actual resolved signatures (including aliases)
        // and declaration authority instead of source spelling.
        if sourceManager == nil && containsSourceLinkedConcreteExtension(signature) {
            return true
        }
        return symbols.lookupAll(fqName: signature.packageFQName + [signature.name]).contains { candidate in
            guard let declaration = symbols.symbol(candidate), declaration.kind == .function,
                  (symbols.isImportedStdlibSymbol(candidate) ||
                      (!declaration.flags.contains(.importedLibrary) &&
                          declaration.declSite.map {
                              sourceManager?.hasBundledDeclarationAuthority(for: $0.start.file) == true
                          } == true)),
                  symbols.externalLinkName(for: candidate) == signature.link,
                  let imported = symbols.functionSignature(for: candidate),
                  declaration.flags.contains(.operatorFunction) == signature.isOperator,
                  !declaration.flags.contains(.inlineFunction) else {
                return false
            }
            return imported.receiverType == receiverType && imported.parameterTypes == parameterTypes
                && imported.returnType == resultType && imported.typeParameterSymbols.isEmpty
                && imported.contextReceiverTypes.isEmpty && imported.contextParameterTypes.isEmpty
                && !imported.isSuspend && imported.canThrow == canThrow
                && !imported.valueParameterHasDefaultValues.contains(true)
                && !imported.valueParameterIsVararg.contains(true)
                && (signature.parameters.isEmpty || imported.hasStableParameterNames)
                && (imported.valueParameterSymbols.compactMap { symbols.symbol($0)?.name }
                    == signature.parameters.map(\.name))
        }
    }
}


extension DataFlowSemaPhase {
    /// Re-check ownership after every imported shell has materialized. The
    /// old registration helper also defers but then decorates a matching
    /// declaration as synthetic; it must only run after this exact check.
    func registerLinkedConcreteExtensionFallback(
        _ signature: BundledLinkedConcreteExtensionSignature,
        receiverType: TypeID,
        parameterTypes: [TypeID] = [],
        resultType: TypeID,
        bundledIndex: BundledDeclarationIndex,
        symbols: SymbolTable,
        interner: StringInterner,
        sourceManager: SourceManager? = nil
    ) {
        precondition(signature.parameters.count == parameterTypes.count)
        if sourceManager == nil && bundledIndex.containsSourceLinkedConcreteExtension(signature) { return }
        if symbols.deferWorkUntilImportedMemberMaterializes(
            at: signature.packageFQName + [signature.name],
            work: { [self] in
                registerLinkedConcreteExtensionFallback(
                    signature, receiverType: receiverType, parameterTypes: parameterTypes, resultType: resultType,
                    bundledIndex: bundledIndex, symbols: symbols, interner: interner,
                    sourceManager: sourceManager
                )
            }
        ) {
            return
        }
        guard !bundledIndex.containsLinkedConcreteExtension(
            signature, receiverType: receiverType, parameterTypes: parameterTypes, resultType: resultType,
            canThrow: false, symbols: symbols, sourceManager: sourceManager
        ) else { return }
        var flags: SymbolFlags = [.synthetic]
        if signature.isOperator {
            flags.insert(.operatorFunction)
            if sourceManager != nil { flags.insert(.postHeaderLinkedConcreteOperatorFallback) }
        }
        registerSyntheticNativeTopLevelFunction(
            named: interner.resolve(signature.name),
            packageFQName: signature.packageFQName,
            receiverType: receiverType,
            parameters: zip(signature.parameters, parameterTypes).map {
                (name: interner.resolve($0.0.name), type: $0.1)
            },
            returnType: resultType, externalLinkName: signature.link,
            flags: flags,
            // Post-header ownership checks must not turn an ordinary source
            // or project declaration into a runtime fallback.
            reuseOnlyMatchingSyntheticFallback: sourceManager != nil,
            symbols: symbols, interner: interner
        )
    }
}


// A concrete invariant extension receiver cannot shadow a different
// instantiation of the same nominal just because its erased owner matches.
// Stay conservative for projections, generic parameters and nested owners.
extension TypeSystem {
    private func hasFullyConcreteInvariantArguments(_ nominal: ClassType, rejectPlatform: Bool = false) -> Bool {
        nominal.enclosingTypeArgs.isEmpty
            && nominalTypeParameterSymbols(for: nominal.classSymbol).count == nominal.args.count
            // Use the same default-invariant normalization as subtyping,
            // but only after the declaration's actual arity is known.
            && normalizedNominalVariances(for: nominal.classSymbol, arity: nominal.args.count).allSatisfy { $0 == .invariant }
            && nominal.args.allSatisfy { argument in
                guard case let .invariant(type) = argument,
                      !rejectPlatform || nullability(of: type) != .platformType else { return false }
                switch kind(of: type) {
                case let .classType(nested): return hasFullyConcreteInvariantArguments(nested, rejectPlatform: rejectPlatform)
                case .primitive, .stringStruct, .unit, .nullableUnit, .platformUnit, .any, .nothing: return true
                default: return false
                }
            }
    }

    func areDistinctConcreteInvariantExtensionReceivers(_ lhs: TypeID, _ rhs: TypeID) -> Bool {
        let left = makeNonNullable(lhs)
        let right = makeNonNullable(rhs)
        guard case let .classType(lhsType) = kind(of: left),
              case let .classType(rhsType) = kind(of: right),
              lhsType.classSymbol == rhsType.classSymbol,
              !lhsType.args.isEmpty, lhsType.args.count == rhsType.args.count,
              hasFullyConcreteInvariantArguments(lhsType), hasFullyConcreteInvariantArguments(rhsType)
        else { return false }
        return !isSubtype(left, right) && !isSubtype(right, left)
    }
    /// A concrete nullable extension receiver and the exact non-null form
    /// are distinct overload identities (not disjoint applicability). Let
    /// ordinary resolution prefer the non-null specialization when viable.
    func isConcreteNullableReceiverSpecialization(fallback: TypeID, ordinary: TypeID) -> Bool {
        guard nullability(of: fallback) == .nullable, nullability(of: ordinary) == .nonNull,
              makeNonNullable(fallback) == ordinary,
              case let .classType(nominal) = kind(of: ordinary), !nominal.args.isEmpty,
              hasFullyConcreteInvariantArguments(nominal, rejectPlatform: true)
        else { return false }
        return true
    }

    /// Even where one inner nominal contains a binder, distinct nominal
    /// constructors cannot be identical arguments of the same invariant owner.
    /// Never reason across projected/unknown owner arguments or nested owners.
    func haveDistinctInvariantReceiverArgumentNominals(_ lhs: TypeID, _ rhs: TypeID) -> Bool {
        guard case let .classType(left) = kind(of: makeNonNullable(lhs)),
              case let .classType(right) = kind(of: makeNonNullable(rhs)),
              left.classSymbol == right.classSymbol, !left.args.isEmpty,
              left.args.count == right.args.count,
              left.enclosingTypeArgs.isEmpty, right.enclosingTypeArgs.isEmpty,
              nominalTypeParameterSymbols(for: left.classSymbol).count == left.args.count,
              normalizedNominalVariances(for: left.classSymbol, arity: left.args.count).allSatisfy({ $0 == .invariant }),
              let symbols = symbolTable
        else { return false }
        var provenDifferent = false
        for (leftArg, rightArg) in zip(left.args, right.args) {
            guard case let .invariant(leftType) = leftArg, case let .invariant(rightType) = rightArg else { return false }
            if leftType == rightType { continue }
            guard case let .classType(leftNominal) = kind(of: leftType),
                  case let .classType(rightNominal) = kind(of: rightType),
                  leftNominal.enclosingTypeArgs.isEmpty, rightNominal.enclosingTypeArgs.isEmpty,
                  nominalTypeParameterSymbols(for: leftNominal.classSymbol).count == leftNominal.args.count,
                  nominalTypeParameterSymbols(for: rightNominal.classSymbol).count == rightNominal.args.count,
                  let leftDecl = symbols.symbol(leftNominal.classSymbol),
                  let rightDecl = symbols.symbol(rightNominal.classSymbol),
                  leftDecl.kind == .class, rightDecl.kind == .class,
                  leftDecl.fqName != rightDecl.fqName
            else { return false }
            provenDifferent = true
        }
        return provenDifferent
    }
}
