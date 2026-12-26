// An exact, conservative source-ownership key for a linked non-generic,
// zero-argument extension. Unlike a BundledMemberKey, it keeps every
// concrete receiver type argument and the return type. Unqualified names,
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

struct BundledLinkedZeroArgExtensionSignature: Hashable, Sendable {
    let packageFQName: [InternedString]
    let name: InternedString
    let receiver: BundledLinkedNominalType
    let result: BundledLinkedNominalType
    let link: String

    init(
        packageFQName: [InternedString],
        name: InternedString,
        receiver: BundledLinkedNominalType,
        result: BundledLinkedNominalType,
        link: String
    ) {
        self.packageFQName = packageFQName
        self.name = name
        self.receiver = receiver
        self.result = result
        self.link = link
    }

    init?(declaration: DeclID, packageFQName: [InternedString], ast: ASTModule) {
        guard case let .funDecl(function)? = ast.arena.decl(declaration),
              function.modifiers.contains(.external),
              function.modifiers.contains(.public),
              function.body == .unit,
              function.typeParams.isEmpty, function.valueParams.isEmpty,
              function.contextReceivers.isEmpty,
              !function.isSuspend, !function.isInline,
              let receiverRef = function.receiverType,
              let resultRef = function.returnType,
              let receiver = BundledLinkedNominalType(fullyQualified: receiverRef, ast: ast),
              let result = BundledLinkedNominalType(fullyQualified: resultRef, ast: ast),
              let annotation = function.annotations.first(where: {
                  $0.name == "kotlin.internal.KsSymbolName"
              }),
              annotation.arguments.count == 1,
              let argument = annotation.arguments.first else {
            return nil
        }
        let link = DataFlowSemaPhase.annotationStringArgumentValue(argument)
        guard !link.isEmpty else { return nil }
        self.init(packageFQName: packageFQName, name: function.name,
                  receiver: receiver, result: result, link: link)
    }
}

extension BundledDeclarationIndex {
    /// The source AST key is exact for its supported fully-qualified shape.
    /// Imported records are matched against materialized semantic signatures
    /// instead of the lossy precomputed owner/name/arity table.
    func containsLinkedZeroArgExtension(
        _ signature: BundledLinkedZeroArgExtensionSignature,
        receiverType: TypeID,
        resultType: TypeID,
        canThrow: Bool,
        symbols: SymbolTable
    ) -> Bool {
        if containsSourceLinkedZeroArgExtension(signature) {
            return true
        }
        return symbols.lookupAll(fqName: signature.packageFQName + [signature.name]).contains { candidate in
            guard symbols.symbol(candidate)?.kind == .function,
                  symbols.isImportedStdlibSymbol(candidate),
                  symbols.externalLinkName(for: candidate) == signature.link,
                  let imported = symbols.functionSignature(for: candidate) else {
                return false
            }
            return imported.receiverType == receiverType && imported.parameterTypes.isEmpty
                && imported.returnType == resultType && imported.typeParameterSymbols.isEmpty
                && !imported.isSuspend && imported.canThrow == canThrow
        }
    }
}


extension DataFlowSemaPhase {
    /// Re-check ownership after every imported shell has materialized. The
    /// old registration helper also defers but then decorates a matching
    /// declaration as synthetic; it must only run after this exact check.
    func registerLinkedZeroArgExtensionFallback(
        _ signature: BundledLinkedZeroArgExtensionSignature,
        receiverType: TypeID,
        resultType: TypeID,
        bundledIndex: BundledDeclarationIndex,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        guard !bundledIndex.containsSourceLinkedZeroArgExtension(signature) else { return }
        if symbols.deferWorkUntilImportedMemberMaterializes(
            at: signature.packageFQName + [signature.name],
            work: { [self] in
                registerLinkedZeroArgExtensionFallback(
                    signature, receiverType: receiverType, resultType: resultType,
                    bundledIndex: bundledIndex, symbols: symbols, interner: interner
                )
            }
        ) {
            return
        }
        guard !bundledIndex.containsLinkedZeroArgExtension(
            signature, receiverType: receiverType, resultType: resultType,
            canThrow: false, symbols: symbols
        ) else { return }
        registerSyntheticNativeTopLevelFunction(
            named: interner.resolve(signature.name),
            packageFQName: signature.packageFQName,
            receiverType: receiverType, parameters: [], returnType: resultType,
            externalLinkName: signature.link, symbols: symbols, interner: interner
        )
    }
}
