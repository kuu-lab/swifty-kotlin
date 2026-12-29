// An exact, conservative source-ownership key for a linked non-generic,
// concrete extension. Unlike a BundledMemberKey, it keeps every
// concrete receiver type argument, named parameter, operator flag and result. Unqualified names,
// projections, aliases expressed with different spelling, and other type
// forms are intentionally not guessed at in this early source index.
struct BundledLinkedNominalType: Hashable, Sendable {
    let fqName: [InternedString]
    let arguments: [BundledLinkedNominalType]
    let nullable: Bool

    init(_ fqName: [InternedString], arguments: [BundledLinkedNominalType] = [], nullable: Bool = false) {
        self.fqName = fqName
        self.arguments = arguments
        self.nullable = nullable
    }

    init?(fullyQualified ref: TypeRefID, ast: ASTModule) {
        guard let named = ast.arena.typeRef(ref)?.namedType,
              named.path.count >= 2,
              named.segments.dropLast().allSatisfy({ $0.args.isEmpty }) else {
            return nil
        }
        var arguments: [BundledLinkedNominalType] = []
        for argument in named.args {
            guard case let .invariant(argumentRef) = argument,
                  let type = BundledLinkedNominalType(fullyQualified: argumentRef, ast: ast) else {
                return nil
            }
            arguments.append(type)
        }
        self.init(named.path, arguments: arguments, nullable: named.nullable)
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
              function.modifiers.contains(.external),
              function.modifiers.contains(.public),
              function.body == .unit,
              function.typeParams.isEmpty,
              function.contextReceivers.isEmpty,
              !function.isSuspend, !function.isInline,
              let receiverRef = function.receiverType,
              let resultRef = function.returnType,
              let receiver = BundledLinkedNominalType(fullyQualified: receiverRef, ast: ast),
              let result = BundledLinkedNominalType(fullyQualified: resultRef, ast: ast),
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
                  let type = BundledLinkedNominalType(fullyQualified: typeRef, ast: ast) else {
                return nil
            }
            parameters.append(BundledLinkedExtensionParameter(name: parameter.name, type: type))
        }
        self.init(packageFQName: packageFQName, name: function.name,
                  receiver: receiver, parameters: parameters,
                  isOperator: function.modifiers.contains(.operator), result: result, link: link)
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
        registerSyntheticNativeTopLevelFunction(
            named: interner.resolve(signature.name),
            packageFQName: signature.packageFQName,
            receiverType: receiverType,
            parameters: zip(signature.parameters, parameterTypes).map {
                (name: interner.resolve($0.0.name), type: $0.1)
            },
            returnType: resultType, externalLinkName: signature.link,
            flags: signature.isOperator ? [.synthetic, .operatorFunction] : [.synthetic],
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
    func areDistinctConcreteInvariantExtensionReceivers(_ lhs: TypeID, _ rhs: TypeID) -> Bool {
        func invariantArguments(_ nominal: ClassType) -> Bool {
            nominal.enclosingTypeArgs.isEmpty
                && nominalTypeParameterSymbols(for: nominal.classSymbol).count == nominal.args.count
                // Use the same default-invariant normalization as subtyping,
                // but only after the declaration's actual arity is known.
                && normalizedNominalVariances(for: nominal.classSymbol, arity: nominal.args.count).allSatisfy { $0 == .invariant }
                && nominal.args.allSatisfy { argument in
                    guard case let .invariant(type) = argument else { return false }
                    return concrete(type)
                }
        }
        func concrete(_ type: TypeID) -> Bool {
            switch kind(of: type) {
            case let .classType(nominal): return invariantArguments(nominal)
            case .primitive, .stringStruct, .unit, .nullableUnit, .platformUnit, .any, .nothing: return true
            default: return false
            }
        }

        let left = makeNonNullable(lhs)
        let right = makeNonNullable(rhs)
        guard case let .classType(lhsType) = kind(of: left),
              case let .classType(rhsType) = kind(of: right),
              lhsType.classSymbol == rhsType.classSymbol,
              !lhsType.args.isEmpty, lhsType.args.count == rhsType.args.count,
              invariantArguments(lhsType), invariantArguments(rhsType)
        else { return false }
        return !isSubtype(left, right) && !isSubtype(right, left)
    }
}
