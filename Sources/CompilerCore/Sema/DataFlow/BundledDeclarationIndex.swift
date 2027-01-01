import Foundation

struct BundledMemberKey: Hashable, Sendable {
    let ownerFQName: [InternedString]
    let name: InternedString
    let arity: Int
}

package struct BundledDeclarationIndex: Sendable {
    static let empty = BundledDeclarationIndex(keys: [], nominalFQNames: [])

    private let keys: Set<BundledMemberKey>
    private let importedDefaultCallKeys: Set<BundledMemberKey>
    private let topLevelFunctionExtensions: Set<BundledMemberKey>
    private let linkedConcreteExtensions: Set<BundledLinkedConcreteExtensionSignature>
    private let linkedConcreteMembers: [BundledLinkedConcreteMemberSignature: Set<SourceRange>]
    private let sourceLinkedMemberProperties: [BundledMemberKey: Set<String>]
    private let sourceComputedMutableMemberProperties: Set<BundledMemberKey>
    private let sourceLinkedMutableMemberProperties: [BundledMemberKey: Set<LinkedExternalPropertyAccessorLinks>]
    private let nominalFQNames: Set<[InternedString]>
    private let importedMemberIndex: PrecomputedBundledMemberIndex?
    // JVM stdlib production intentionally indexes its user-origin source files.
    // Retain that exact authority for structural generated-copy overlap checks.
    private let indexedUserSourceFiles: Set<FileID>

    init(
        keys: Set<BundledMemberKey> = [],
        importedDefaultCallKeys: Set<BundledMemberKey> = [],
        topLevelFunctionExtensions: Set<BundledMemberKey> = [],
        linkedConcreteExtensions: Set<BundledLinkedConcreteExtensionSignature> = [],
        linkedConcreteMembers: [BundledLinkedConcreteMemberSignature: Set<SourceRange>] = [:],
        nominalFQNames: Set<[InternedString]> = [],
        sourceLinkedMemberProperties: [BundledMemberKey: Set<String>] = [:],
        sourceComputedMutableMemberProperties: Set<BundledMemberKey> = [],
        sourceLinkedMutableMemberProperties: [BundledMemberKey: Set<LinkedExternalPropertyAccessorLinks>] = [:],
        importedMemberIndex: PrecomputedBundledMemberIndex? = nil,
        indexedUserSourceFiles: Set<FileID> = []
    ) {
        self.keys = keys
        self.importedDefaultCallKeys = importedDefaultCallKeys
        self.topLevelFunctionExtensions = topLevelFunctionExtensions
        self.linkedConcreteExtensions = linkedConcreteExtensions
        self.linkedConcreteMembers = linkedConcreteMembers
        self.nominalFQNames = nominalFQNames
        self.sourceLinkedMemberProperties = sourceLinkedMemberProperties
        self.sourceComputedMutableMemberProperties = sourceComputedMutableMemberProperties
        self.sourceLinkedMutableMemberProperties = sourceLinkedMutableMemberProperties
        self.importedMemberIndex = importedMemberIndex
        self.indexedUserSourceFiles = indexedUserSourceFiles
    }

    func indexesUserSource(_ file: FileID) -> Bool {
        indexedUserSourceFiles.contains(file)
    }

    func contains(_ key: BundledMemberKey) -> Bool {
        keys.contains(key)
            || importedMemberIndex?.contains(owner: key.ownerFQName, name: key.name, arity: key.arity) == true
    }

    func contains(owner: [InternedString], name: InternedString, arity: Int) -> Bool {
        contains(BundledMemberKey(ownerFQName: owner, name: name, arity: arity))
    }

    func contains(ownerFQName: [InternedString], name: InternedString, arity: Int) -> Bool {
        contains(owner: ownerFQName, name: name, arity: arity)
    }

    func contains(ownerFQName: [InternedString], name: InternedString) -> Bool {
        keys.contains { $0.ownerFQName == ownerFQName && $0.name == name }
            || importedMemberIndex?.contains(owner: ownerFQName, name: name) == true
    }

    /// An imported member may own a positional call with trailing defaults
    /// without changing the declaration's full arity in the ordinary index.
    func containsImportedDefaultedMember(ownerFQName: [InternedString], name: InternedString, arity: Int) -> Bool {
        importedDefaultCallKeys.contains(BundledMemberKey(ownerFQName: ownerFQName, name: name, arity: arity))
    }

    // The member inventory also includes properties and nominal members; only
    // explicit lexical top-level extension declarations are evidence here.
    func containsSourceTopLevelFunctionExtension(
        ownerFQName: [InternedString], name: InternedString, arity: Int
    ) -> Bool {
        topLevelFunctionExtensions.contains(BundledMemberKey(ownerFQName: ownerFQName, name: name, arity: arity))
    }

    func containsSourceLinkedConcreteExtension(_ signature: BundledLinkedConcreteExtensionSignature) -> Bool {
        linkedConcreteExtensions.contains(signature)
    }

    func containsSourceLinkedConcreteMember(_ signature: BundledLinkedConcreteMemberSignature) -> Bool {
        linkedConcreteMembers[signature]?.count == 1
    }

    func containsNominal(fqName: [InternedString]) -> Bool {
        nominalFQNames.contains(fqName)
    }

    // A shape-only index cannot distinguish a property from a zero-argument
    // function or extension. Only the actual bundled linked member can own
    // the external getter ABI; old artifacts still use their existing bridge.
    func containsSourceLinkedMemberProperty(owner: [InternedString], name: InternedString, link: String) -> Bool {
        sourceLinkedMemberProperties[BundledMemberKey(ownerFQName: owner, name: name, arity: 0)] == [link]
    }

    func containsSourceComputedMutableMemberProperty(ownerFQName: [InternedString], name: InternedString) -> Bool {
        sourceComputedMutableMemberProperties.contains(BundledMemberKey(ownerFQName: ownerFQName, name: name, arity: 0))
    }

    func containsSourceLinkedMutableMemberProperty(
        ownerFQName: [InternedString], name: InternedString, links: LinkedExternalPropertyAccessorLinks
    ) -> Bool {
        sourceLinkedMutableMemberProperties[BundledMemberKey(ownerFQName: ownerFQName, name: name, arity: 0)] == [links]
    }

    mutating func insert(_ key: BundledMemberKey) {
        self = BundledDeclarationIndex(
            keys: keys.union([key]),
            importedDefaultCallKeys: importedDefaultCallKeys,
            topLevelFunctionExtensions: topLevelFunctionExtensions,
            linkedConcreteExtensions: linkedConcreteExtensions,
            linkedConcreteMembers: linkedConcreteMembers,
            nominalFQNames: nominalFQNames,
            sourceLinkedMemberProperties: sourceLinkedMemberProperties,
            sourceComputedMutableMemberProperties: sourceComputedMutableMemberProperties,
            sourceLinkedMutableMemberProperties: sourceLinkedMutableMemberProperties,
            importedMemberIndex: importedMemberIndex,
            indexedUserSourceFiles: indexedUserSourceFiles
        )
    }

    mutating func insertImportedStdlibSymbols(
        keys: Set<BundledMemberKey>,
        precomputedMemberIndex: PrecomputedBundledMemberIndex? = nil
    ) {
        self = BundledDeclarationIndex(
            keys: self.keys.union(keys),
            importedDefaultCallKeys: importedDefaultCallKeys,
            topLevelFunctionExtensions: topLevelFunctionExtensions,
            linkedConcreteExtensions: linkedConcreteExtensions,
            linkedConcreteMembers: linkedConcreteMembers,
            nominalFQNames: nominalFQNames,
            sourceLinkedMemberProperties: sourceLinkedMemberProperties,
            sourceComputedMutableMemberProperties: sourceComputedMutableMemberProperties,
            sourceLinkedMutableMemberProperties: sourceLinkedMutableMemberProperties,
            importedMemberIndex: precomputedMemberIndex ?? importedMemberIndex,
            indexedUserSourceFiles: indexedUserSourceFiles
        )
    }

    package static var precomputedMemberIndexFormatVersion: UInt32 { PrecomputedBundledMemberIndex.version }

    package static func hasCurrentPrecomputedMemberIndexHeader(_ data: Data, totalByteCount: UInt64) -> Bool {
        PrecomputedBundledMemberIndex.entryCount(in: data, totalByteCount: totalByteCount) != nil
    }

    package static func precomputedMemberIndexData(
        records: [MetadataRecord],
        interner: StringInterner
    ) -> Data {
        var keys: Set<BundledMemberKey> = []
        for record in records {
            let arity: Int
            switch record.kind {
            case .function, .constructor:
                arity = record.arity
            case .property, .field:
                arity = 0
            default:
                continue
            }

            let ownerString = record.receiverOwnerFQName.flatMap { $0.isEmpty ? nil : $0 }
                ?? record.fqName.lastIndex(of: ".").map { String(record.fqName[..<$0]) } ?? ""
            let nameString = record.fqName.lastIndex(of: ".")
                .map { String(record.fqName[record.fqName.index(after: $0)...]) }
                ?? record.fqName
            let owner = ownerString.isEmpty
                ? []
                : ownerString.split(separator: ".").map { interner.intern(String($0)) }
            keys.insert(BundledMemberKey(
                ownerFQName: owner,
                name: interner.intern(nameString),
                arity: arity
            ))
        }
        return PrecomputedBundledMemberIndex.encode(keys: keys, interner: interner)
    }

    static func build(
        ast: ASTModule,
        sourceManager: SourceManager,
        interner: StringInterner,
        includeUserSources: Bool = false
    ) -> BundledDeclarationIndex {
        let extraFiles = includeUserSources ? Set(sourceManager.fileIDs().filter { sourceManager.origin(of: $0) == .user }) : []
        let memberOwnership = buildSourceMemberOwnership(ast: ast, sourceManager: sourceManager, interner: interner)
        let (sourceKeys, extensions, linkedExtensions) = buildKeys(ast: ast, sourceManager: sourceManager, interner: interner, extraFiles: extraFiles)
        return BundledDeclarationIndex(
            keys: sourceKeys,
            importedDefaultCallKeys: memberOwnership.importedDefaultCallKeys,
            topLevelFunctionExtensions: extensions,
            linkedConcreteExtensions: linkedExtensions,
            linkedConcreteMembers: memberOwnership.linkedConcreteMembers,
            nominalFQNames: buildNominalFQNames(ast: ast, sourceManager: sourceManager, interner: interner, extraFiles: extraFiles),
            sourceLinkedMemberProperties: memberOwnership.linkedMemberProperties,
            sourceComputedMutableMemberProperties: memberOwnership.computedMutableMemberProperties,
            sourceLinkedMutableMemberProperties: memberOwnership.linkedMutableMemberProperties,
            indexedUserSourceFiles: extraFiles
        )
    }

    /// An unnamed companion's AST name is empty, but Sema registers it as
    /// Companion. All AST ownership collectors must agree with that identity.
    private static func bundledObjectOwnerName(_ object: ObjectDecl, interner: StringInterner) -> InternedString {
        if object.modifiers.contains(.companion), interner.resolve(object.name).isEmpty {
            return interner.intern("Companion")
        }
        return object.name
    }

    private static func buildSourceMemberOwnership(
        ast: ASTModule, sourceManager: SourceManager, interner: StringInterner
    ) -> (
        linkedConcreteMembers: [BundledLinkedConcreteMemberSignature: Set<SourceRange>],
        linkedMemberProperties: [BundledMemberKey: Set<String>],
        computedMutableMemberProperties: Set<BundledMemberKey>,
        linkedMutableMemberProperties: [BundledMemberKey: Set<LinkedExternalPropertyAccessorLinks>],
        importedDefaultCallKeys: Set<BundledMemberKey>
    ) {
        let bundled = bundledFileIDs(in: sourceManager)
        var result: [BundledMemberKey: Set<String>] = [:]
        var computed: Set<BundledMemberKey> = []
        var linked: [BundledMemberKey: Set<LinkedExternalPropertyAccessorLinks>] = [:]
        var linkedMembers: [BundledLinkedConcreteMemberSignature: Set<SourceRange>] = [:]
        var importedDefaultCallKeys: Set<BundledMemberKey> = []
        func collectMembers(_ decl: Decl, parent: [InternedString], authored: Bool, importedClassfile: Bool) {
            let shape: (name: InternedString, properties: [DeclID], functions: [DeclID], isInterface: Bool)
            switch decl {
            case let .classDecl(value): shape = (value.name, value.memberProperties, value.memberFunctions, false)
            case let .interfaceDecl(value): shape = (value.name, value.memberProperties, value.memberFunctions, true)
            case let .objectDecl(value): shape = (bundledObjectOwnerName(value, interner: interner), value.memberProperties, value.memberFunctions, false)
            default: return
            }
            let owner = parent + [shape.name]
            if authored, case .classDecl = decl {
                for id in shape.functions {
                    if let signature = BundledLinkedConcreteMemberSignature(declaration: id, ownerFQName: owner, ast: ast),
                       case let .funDecl(function)? = ast.arena.decl(id) {
                        linkedMembers[signature, default: []].insert(function.range)
                    }
                }
            }
            if importedClassfile {
                for id in shape.functions {
                    guard case let .funDecl(function)? = ast.arena.decl(id),
                          function.receiverType == nil, function.contextReceivers.isEmpty, function.typeParams.isEmpty,
                          function.modifiers.intersection([.private, .protected, .internal]).isEmpty,
                          !function.valueParams.contains(where: \.isVararg)
                    else { continue }
                    var arity = function.valueParams.count
                    for parameter in function.valueParams.reversed() {
                        guard parameter.defaultValue != nil else { break }
                        arity -= 1
                        importedDefaultCallKeys.insert(BundledMemberKey(ownerFQName: owner, name: function.name, arity: arity))
                    }
                }
            }
            for id in shape.properties {
                guard case let .propertyDecl(property)? = ast.arena.decl(id) else { continue }
                // Preserve the existing abstract-interface linked contract.
                // Classes need an explicit public external read-only member,
                // not a computed accessor or an ordinary stored field.
                if (shape.isInterface || (!property.isVar && property.modifiers.contains(.external)
                        && property.modifiers.intersection([.private, .protected, .internal, .abstract, .expect]).isEmpty)),
                   property.receiverType == nil,
                   property.getter == nil, property.setter == nil,
                   property.initializer == nil, property.delegateExpression == nil, property.delegateBody == nil,
                   property.explicitBackingField == nil,
                   let annotation = property.annotations.first(where: {
                       KnownCompilerAnnotation.ksSymbolName.matches($0.name)
                   }), let argument = annotation.arguments.first
                {
                    let link = DataFlowSemaPhase.annotationStringArgumentValue(argument)
                    if !link.isEmpty {
                        result[BundledMemberKey(ownerFQName: owner, name: property.name, arity: 0), default: []].insert(link)
                    }
                }
                guard property.receiverType == nil, property.isVar,
                      property.modifiers.intersection([.private, .protected, .internal, .abstract, .expect]).isEmpty,
                      property.initializer == nil, property.delegateExpression == nil,
                      property.delegateBody == nil, property.explicitBackingField == nil
                else { continue }
                let key = BundledMemberKey(ownerFQName: owner, name: property.name, arity: 0)
                if property.modifiers.contains(.external) {
                    if case .classDecl = decl,
                       property.contextReceivers.isEmpty, property.typeParams.isEmpty,
                       property.getter == nil, property.setter == nil,
                       let links = DataFlowSemaPhase.explicitExternalPropertyAccessorLinks(property)
                    {
                        linked[key, default: []].insert(links)
                    }
                    continue
                }
                guard let getter = property.getter, getter.body != .unit,
                      let setter = property.setter, setter.body != .unit,
                      (getter.visibility ?? .public) == .public,
                      (setter.visibility ?? .public) == .public
                else { continue }
                computed.insert(key)
            }
            for nested in decl.nestedNominalDecls {
                if let child = ast.arena.decl(nested) {
                    collectMembers(child, parent: owner, authored: authored, importedClassfile: importedClassfile)
                }
            }
        }
        for file in ast.sortedFiles where bundled.contains(file.fileID) {
            let authored = sourceManager.origin(of: file.fileID) == .bundledStdlib
                && sourceManager.hasBundledDeclarationAuthority(for: file.fileID)
            let importedClassfile = sourceManager.jvmProvenance(of: file.fileID) == .importedClassfile
            for id in file.topLevelDecls {
                guard let decl = ast.arena.decl(id) else { continue }
                collectMembers(decl, parent: file.packageFQName, authored: authored, importedClassfile: importedClassfile)
            }
        }
        return (linkedMembers, result, computed, linked, importedDefaultCallKeys)
    }

    static func build(sourceManager: SourceManager, symbols: SymbolTable, types: TypeSystem) -> BundledDeclarationIndex {
        buildFromSymbols(
            symbols: symbols,
            types: types,
            sourceManager: sourceManager,
            interner: nil
        )
    }


    static func memberKey(
        for symbol: SemanticSymbol,
        symbolID: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> BundledMemberKey? {
        makeMemberKey(
            for: symbol,
            symbolID: symbolID,
            symbols: symbols,
            types: types,
            interner: interner
        )
    }

    static func ownerFQName(
        declaredOwnerFQName: [InternedString],
        receiverType: TypeID?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> [InternedString] {
        ownerFQName(
            declaredOwnerFQName: declaredOwnerFQName,
            receiverType: receiverType,
            symbols: symbols,
            types: types,
            interner: Optional(interner)
        ) ?? declaredOwnerFQName
    }

    func warnSyntheticOverlaps(
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        sourceManager: SourceManager? = nil
    ) {
        var reported: Set<BundledMemberKey> = []
        for symbol in symbols.allSymbols() {
            guard symbol.flags.contains(.synthetic) else { continue }
            guard !symbol.flags.contains(.importedLibrary) else { continue }
            guard symbol.kind == .function || symbol.kind == .property else { continue }
            guard symbol.generatedAnnotationValueMethod(symbols: symbols, types: types, interner: interner) == nil else {
                continue
            }
            guard !Self.isImportedEnumStaticEntries(symbol, symbols: symbols, interner: interner) else {
                continue
            }
            guard !Self.isSyntheticPropertyAccessor(symbol, symbols: symbols) else {
                continue
            }
            guard let key = Self.memberKey(
                for: symbol,
                symbolID: symbol.id,
                symbols: symbols,
                types: types,
                interner: interner
            )
            else { continue }
            guard !Self.isSyntheticAliasForSourceBackedMember(symbol, symbols: symbols) else {
                continue
            }
            guard !Self.isSyntheticAliasForSourceBackedProperty(
                symbol,
                key: key,
                symbols: symbols,
                types: types,
                interner: interner
            ) else {
                continue
            }
            if Self.isGeneratedDataClassCopyWithBundledExtension(
                symbol,
                key: key,
                symbols: symbols,
                types: types,
                sourceManager: sourceManager,
                indexedUserSourceFiles: indexedUserSourceFiles
            ) {
                continue
            }
            if Self.isSyntheticJoinToTransformOverload(symbol.id, key: key, symbols: symbols, types: types, interner: interner) {
                continue
            }
            if hasOnlyDistinctLinkedGenericExtensionOverloads(symbol.id, symbols: symbols, types: types, sourceManager: sourceManager) {
                continue
            }
            if Self.isSyntheticCInteropPointerOperatorOverlap(
                symbol,
                key: key,
                symbols: symbols,
                types: types,
                interner: interner,
                sourceManager: sourceManager
            ) {
                continue
            }
            guard contains(key) else { continue }
            if Self.isDistinctLinkedInterfaceOverload(symbol, symbols: symbols, sourceManager: sourceManager)
                || Self.isDistinctLinkedConcreteExtensionOverload(symbol, symbols: symbols, types: types, sourceManager: sourceManager)
                || isDistinctAuthoredLinkedMemberOverload(symbol, key: key, symbols: symbols, sourceManager: sourceManager)
                || Self.isDistinctImportedClassfileMemberOverload(symbol, key: key, symbols: symbols, types: types, sourceManager: sourceManager)
            {
                continue
            }
            if Self.isCompilerDefinedNominalMemberWithBundledExtension(
                symbol,
                key: key,
                symbols: symbols,
                types: types,
                interner: interner,
                sourceManager: sourceManager
            ) {
                continue
            }
            if Self.isSyntheticOverlapWithSourceBackedMutableCollectionExtension(
                symbol,
                key: key,
                symbols: symbols,
                types: types,
                interner: interner,
                sourceManager: sourceManager
            ) {
                continue
            }
            if Self.isSyntheticMutableListCollectionOverload(
                symbol.id,
                key: key,
                symbols: symbols,
                types: types,
                interner: interner
            ) {
                continue
            }
            guard reported.insert(key).inserted else { continue }

            let ownerDisplay = key.ownerFQName.map { interner.resolve($0) }.joined(separator: ".")
            let memberDisplay = interner.resolve(key.name)
            diagnostics.warning(
                "KSWIFTK-SEMA-0102",
                "Synthetic stub '\(memberDisplay)' on '\(ownerDisplay)' (arity \(key.arity)) duplicates bundled stdlib declaration; KSP-002 skip guard missed.",
                range: nil
            )
        }
    }

    /// Actual compiler-defined members and bundled package extensions are
    /// distinct declarations. The coarse member index folds both to the
    /// receiver owner, so check their real owners and signatures here.
    private static func isCompilerDefinedNominalMemberWithBundledExtension(
        _ symbol: SemanticSymbol,
        key: BundledMemberKey,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        sourceManager: SourceManager?
    ) -> Bool {
        guard symbol.kind == .function,
              let ownerID = symbols.parentSymbol(for: symbol.id),
              let owner = symbols.symbol(ownerID), owner.kind == .class,
              let member = symbols.functionSignature(for: symbol.id),
              let receiver = member.receiverType,
              types.nullability(of: receiver) == .nonNull,
              key.ownerFQName == owner.fqName,
              symbol.fqName == owner.fqName + [symbol.name],
              member.typeParameterSymbols.isEmpty,
              !member.isSuspend,
              member.contextReceiverTypes.isEmpty,
              member.contextParameterTypes.isEmpty
        else { return false }

        let isPrimitiveMember: Bool = switch types.kind(of: receiver) {
        case .primitive, .stringStruct:
            symbol.flags.contains(.compilerDefinedMember)
                && owner.fqName == receiverOwnerFQName(
                    for: receiver, symbols: symbols, types: types, interner: interner
                )
        default:
            false
        }
        let isAnyMember = ownerID == types.anyClassSymbol
            && types.isSubtype(types.anyType, receiver)
        guard isPrimitiveMember || isAnyMember else { return false }

        func isBundledFunction(_ id: SymbolID) -> Bool {
            guard id != symbol.id, let candidate = symbols.symbol(id), candidate.kind == .function,
                  !symbols.isSyntheticStubSymbol(id)
            else { return false }
            return symbols.isImportedStdlibSymbol(id)
                || (candidate.declSite.map { sourceManager?.origin(of: $0.start.file)?.isBundledStdlib == true } ?? false)
        }

        // Never hide a true collision under the nominal member's own FQN.
        guard !symbols.lookupAll(fqName: symbol.fqName).contains(where: isBundledFunction) else { return false }
        let extensionFQName = Array(owner.fqName.dropLast()) + [key.name]
        // Any's genuine non-null member must coexist with a nullable
        // package extension. The latter cannot replace the former.
        let extensionReceiver = isAnyMember ? types.nullableAnyType : receiver
        if symbols.lookupAll(fqName: extensionFQName).contains(where: { candidateID in
            guard isBundledFunction(candidateID),
                  let candidate = symbols.functionSignature(for: candidateID),
                  candidate.receiverType == extensionReceiver,
                  candidate.typeParameterSymbols.isEmpty,
                  !candidate.isSuspend,
                  candidate.contextReceiverTypes.isEmpty,
                  candidate.contextParameterTypes.isEmpty
            else { return false }
            return candidate.parameterTypes == member.parameterTypes
                && candidate.returnType == member.returnType
                && candidate.valueParameterIsVararg == member.valueParameterIsVararg
                && candidate.valueParameterHasDefaultValues == member.valueParameterHasDefaultValues
        }) {
            return true
        }

        guard isPrimitiveMember else { return false }

        // A declared package extension with different parameter types also
        // occupies this coarse arity key without replacing the nominal
        // primitive member (for example, Char.plus(String) versus plus(Int)).
        let nullableReceiver = types.makeNullable(receiver)
        var hasDistinctOverload = false
        for candidateID in symbols.lookupByShortName(key.name) {
            guard isBundledFunction(candidateID),
                  let extensionSymbol = symbols.symbol(candidateID),
                  extensionSymbol.fqName.first == owner.fqName.first,
                  let packageID = symbols.lookup(fqName: Array(extensionSymbol.fqName.dropLast())),
                  symbols.symbol(packageID)?.kind == .package,
                  let candidate = symbols.functionSignature(for: candidateID),
                  let candidateReceiver = candidate.receiverType,
                  candidateReceiver == receiver || candidateReceiver == nullableReceiver,
                  candidate.parameterTypes.count == member.parameterTypes.count
            else { continue }
            // A nullable receiver belongs to an extension, not the non-null
            // language member. The coarse receiver-owner key cannot tell them
            // apart. Still reject an actual same-receiver/parameter collision,
            // even if another distinct package overload was also found.
            guard candidateReceiver != receiver || candidate.parameterTypes != member.parameterTypes else { return false }
            if candidate.typeParameterSymbols.isEmpty, !candidate.isSuspend,
               candidate.contextReceiverTypes.isEmpty, candidate.contextParameterTypes.isEmpty
            {
                hasDistinctOverload = true
            }
        }
        return hasDistinctOverload
    }

    // Imported `entries` records carry no `.static` flag, so the qualified
    // `E.entries` read of an imported enum always resolves through the
    // synthetic static property registered at import time. That property
    // shares its key with the imported record by design.
    private static func isImportedEnumStaticEntries(
        _ symbol: SemanticSymbol,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> Bool {
        guard symbol.kind == .property,
              symbol.flags.contains(.static),
              interner.resolve(symbol.name) == "entries",
              let ownerID = symbols.parentSymbol(for: symbol.id),
              let owner = symbols.symbol(ownerID)
        else {
            return false
        }
        return owner.kind == .enumClass && owner.flags.contains(.importedLibrary)
    }

    /// The coarse receiver/name/arity index folds an authored data-class
    /// copy member and a package extension together. Their JVM ABI owners
    /// are distinct; only the actual header-generated member can claim this
    /// exception, and only for an alpha-equivalent bundled extension.
    private static func isGeneratedDataClassCopyWithBundledExtension(
        _ symbol: SemanticSymbol,
        key: BundledMemberKey,
        symbols: SymbolTable,
        types: TypeSystem,
        sourceManager: SourceManager?,
        indexedUserSourceFiles: Set<FileID>
    ) -> Bool {
        func hasAuthority(_ file: FileID) -> Bool {
            sourceManager?.hasBundledDeclarationAuthority(for: file) == true
                || (indexedUserSourceFiles.contains(file) && sourceManager?.origin(of: file) == .user)
        }
        guard symbol.kind == .function, symbols.isGeneratedDataClassCopy(symbol.id),
              let ownerID = symbols.parentSymbol(for: symbol.id),
              let owner = symbols.symbol(ownerID), owner.fqName == key.ownerFQName,
              owner.flags.contains(.dataType),
              let ownerFile = symbols.sourceFileID(for: ownerID) ?? owner.declSite?.start.file,
              ownerFile == symbol.declSite?.start.file,
              hasAuthority(ownerFile),
              let member = symbols.functionSignature(for: symbol.id),
              let memberReceiver = member.receiverType,
              let memberBinders = invariantReceiverBinders(memberReceiver, ownerID: ownerID, types: types),
              memberBinders == member.typeParameterSymbols,
              member.classTypeParameterCount == memberBinders.count,
              member.parameterTypes.count == key.arity,
              member.valueParameterHasDefaultValues == Array(repeating: true, count: key.arity),
              !member.valueParameterIsVararg.contains(true),
              !member.isSuspend, member.contextReceiverTypes.isEmpty, member.contextParameterTypes.isEmpty
        else { return false }

        if let parent = symbols.parentSymbol(for: ownerID), symbols.symbol(parent)?.kind != .package {
            return false
        }
        guard !symbols.lookupAll(fqName: symbol.fqName).contains(where: { candidateID in
            candidateID != symbol.id && symbols.symbol(candidateID)?.kind == .function
                && !symbols.isSyntheticStubSymbol(candidateID)
        }) else { return false }

        let extensionFQName = Array(owner.fqName.dropLast()) + [symbol.name]
        let candidates = symbols.lookupAll(fqName: extensionFQName).compactMap { candidateID -> FunctionSignature? in
            guard let candidate = symbols.symbol(candidateID), candidate.kind == .function,
                  candidate.flags.intersection([.memberExtension, .localFunction]).isEmpty,
                  !symbols.isSyntheticStubSymbol(candidateID),
                  symbols.isImportedStdlibSymbol(candidateID)
                      || (symbols.sourceFileID(for: candidateID) ?? candidate.declSite?.start.file)
                        .map(hasAuthority) == true,
                  let signature = symbols.functionSignature(for: candidateID),
                  signature.parameterTypes.count == key.arity,
                  let receiver = signature.receiverType,
                  case let .classType(receiverClass) = types.kind(of: types.makeNonNullable(receiver)),
                  symbols.symbol(receiverClass.classSymbol)?.fqName == owner.fqName
            else { return nil }
            // Header collection attaches top-level extensions to their
            // receiver nominal for lookup. The lexical FQName and explicit
            // member/local flags, not that parent edge, identify the package
            // declaration.
            return signature
        }
        guard !candidates.isEmpty else { return false }
        let memberBounds = memberBinders.map { binder in
            let bounds = symbols.typeParameterUpperBounds(for: binder)
            return bounds.isEmpty ? [types.nullableAnyType] : bounds
        }
        return candidates.contains { extensionSignature in
            guard extensionSignature.classTypeParameterCount == 0,
                  let receiver = extensionSignature.receiverType,
                  let binders = invariantReceiverBinders(receiver, ownerID: ownerID, types: types),
                  binders.count == memberBinders.count,
                  Set(binders) == Set(extensionSignature.typeParameterSymbols),
                  extensionSignature.typeParameterSymbols.count == binders.count,
                  extensionSignature.reifiedTypeParameterIndices.isEmpty,
                  extensionSignature.valueParameterHasDefaultValues == member.valueParameterHasDefaultValues,
                  !extensionSignature.valueParameterIsVararg.contains(true),
                  extensionSignature.isSuspend == member.isSuspend,
                  extensionSignature.contextReceiverTypes.isEmpty,
                  extensionSignature.contextParameterTypes.isEmpty
            else { return false }

            func align(_ type: TypeID) -> TypeID {
                alphaAlignedMethodType(type, sourceParameters: binders, targetParameters: memberBinders, types: types)
            }
            guard align(receiver) == memberReceiver,
                  extensionSignature.parameterTypes.map(align) == member.parameterTypes,
                  align(extensionSignature.returnType) == member.returnType
            else { return false }
            let bounds = methodTypeParameterBounds(extensionSignature, types: types)
            let alignedBounds = binders.compactMap { binder -> [TypeID]? in
                guard let index = extensionSignature.typeParameterSymbols.firstIndex(of: binder),
                      bounds.indices.contains(index) else { return nil }
                return bounds[index].map(align)
            }
            return methodUpperBoundSetsMatch(alignedBounds, memberBounds, types: types)
        }
    }

    private static func invariantReceiverBinders(
        _ receiver: TypeID,
        ownerID: SymbolID,
        types: TypeSystem
    ) -> [SymbolID]? {
        guard case let .classType(owner) = types.kind(of: receiver),
              owner.classSymbol == ownerID
        else { return nil }

        var binders: [SymbolID] = []
        for argument in owner.args {
            guard case let .invariant(type) = argument,
                  case let .typeParam(binder) = types.kind(of: type)
            else { return nil }
            binders.append(binder.symbol)
        }
        return Set(binders).count == binders.count ? binders : nil
    }

    private static func isSyntheticPropertyAccessor(
        _ symbol: SemanticSymbol,
        symbols: SymbolTable
    ) -> Bool {
        guard symbol.kind == .function,
              let propertySymbol = symbols.parentSymbol(for: symbol.id),
              symbols.symbol(propertySymbol)?.kind == .property
        else {
            return false
        }

        return symbols.extensionPropertyGetterAccessor(for: propertySymbol) == symbol.id
            || symbols.extensionPropertySetterAccessor(for: propertySymbol) == symbol.id
            || symbols.accessorOwnerProperty(for: symbol.id) == propertySymbol
    }

    private static func isSyntheticOverlapWithSourceBackedMutableCollectionExtension(
        _ symbol: SemanticSymbol,
        key: BundledMemberKey,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        sourceManager: SourceManager?
    ) -> Bool {
        guard key.arity == 1, symbol.kind == .function, symbol.declSite == nil, symbol.visibility == .public,
              key.ownerFQName == ["kotlin", "collections", "MutableCollection"].map(interner.intern),
              symbol.fqName == key.ownerFQName + [key.name],
              let owner = symbols.parentSymbol(for: symbol.id),
              let ownerInfo = symbols.symbol(owner), ownerInfo.kind == .interface, ownerInfo.fqName == key.ownerFQName,
              let member = symbols.functionSignature(for: symbol.id),
              let binder = member.typeParameterSymbols.first,
              member.typeParameterSymbols == types.nominalTypeParameterSymbols(for: owner),
              member.classTypeParameterCount == 1
        else { return false }

        let operation = interner.resolve(key.name)
        let filtering = operation == "removeAll" || operation == "retainAll"
        let single = operation == "remove"
        let label = interner.intern(single ? "element" : "elements")
        let element = types.make(.typeParam(TypeParamType(symbol: binder)))
        let package = Array(key.ownerFQName.dropLast())

        func mutationParameterLabel(_ signature: FunctionSignature) -> InternedString? {
            guard signature.typeParameterSymbols.count == 1, signature.parameterTypes.count == 1,
                  signature.valueParameterSymbols.count == 1, signature.hasStableParameterNames,
                  signature.returnType == types.booleanType, !signature.isSuspend,
                  signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                  signature.reifiedTypeParameterIndices.isEmpty,
                  !signature.valueParameterHasDefaultValues.contains(true),
                  !signature.valueParameterIsVararg.contains(true)
            else { return nil }
            return symbols.symbol(signature.valueParameterSymbols[0])?.name
        }

        func matches(_ type: TypeID, _ path: [String], _ argument: TypeArg) -> Bool {
            guard let nominal = symbols.lookupNominal(fqName: path.map(interner.intern)) else { return false }
            return types.kind(of: type) == .classType(ClassType(classSymbol: nominal, args: [argument]))
        }

        let collection = ["kotlin", "collections", "Collection"]
        guard single || filtering || operation == "addAll",
              symbols.externalLinkName(for: symbol.id) == "__kk_mutable_collection_\(operation)_throwing",
              mutationParameterLabel(member) == label,
              let receiver = member.receiverType,
              types.kind(of: receiver) == .classType(ClassType(classSymbol: owner, args: [.invariant(element)])),
              single ? member.parameterTypes[0] == element : matches(member.parameterTypes[0], collection, .out(element))
        else { return false }

        func isBundledFunction(_ id: SymbolID) -> Bool {
            guard let candidate = symbols.symbol(id), candidate.kind == .function,
                  !symbols.isSyntheticStubSymbol(id),
                  candidate.flags.intersection([.memberExtension, .localFunction]).isEmpty
            else { return false }
            return symbols.isImportedStdlibSymbol(id) || (!candidate.flags.contains(.importedLibrary)
                && candidate.declSite.map { sourceManager?.hasBundledDeclarationAuthority(for: $0.start.file) == true } == true)
        }

        guard !symbols.lookupAll(fqName: symbol.fqName).contains(where: { id in
            isBundledFunction(id) && symbols.functionSignature(for: id)?.parameterTypes.count == key.arity
        }) else { return false }

        let extensions = symbols.lookupAll(fqName: package + [key.name]).compactMap { id -> FunctionSignature? in
            guard isBundledFunction(id), symbols.symbol(id)?.visibility == .public,
                  let signature = symbols.functionSignature(for: id),
                  signature.parameterTypes.count == key.arity, let receiver = signature.receiverType,
                  case let .classType(nominal) = types.kind(of: receiver), nominal.classSymbol == owner
            else { return nil }
            return signature
        }
        return !extensions.isEmpty && extensions.allSatisfy { signature in
            guard signature.classTypeParameterCount == 0, signature.canThrow == member.canThrow,
                  let sourceLabel = mutationParameterLabel(signature), let receiver = signature.receiverType,
                  methodTypeParameterBounds(signature, types: types) == [[types.nullableAnyType]]
            else { return false }
            func align(_ type: TypeID) -> TypeID {
                alphaAlignedMethodType(type, sourceParameters: signature.typeParameterSymbols,
                                       targetParameters: member.typeParameterSymbols, types: types)
            }
            let argument = align(signature.parameterTypes[0])
            let target = types.kind(of: align(receiver))
            if filtering, sourceLabel == interner.intern("predicate") {
                return target == .classType(ClassType(classSymbol: owner, args: [.invariant(element)]))
                    && types.kind(of: argument) == .functionType(FunctionType(params: [element], returnType: types.booleanType))
            }
            guard sourceLabel == label else { return false }
            if target == .classType(ClassType(classSymbol: owner, args: [.out(element)])) {
                return single ? argument == element : filtering && matches(argument, collection, .invariant(element))
            }
            guard !single, target == .classType(ClassType(classSymbol: owner, args: [.in(element)]))
            else { return false }
            return matches(argument, ["kotlin", "Array"], .out(element))
                || matches(argument, ["kotlin", "collections", "Iterable"], .invariant(element))
                || matches(argument, ["kotlin", "sequences", "Sequence"], .invariant(element))
        }
    }

    private static func isSyntheticCInteropPointerOperatorOverlap(
        _ symbol: SemanticSymbol,
        key: BundledMemberKey,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        sourceManager: SourceManager?
    ) -> Bool {
        let cinteropPackage = [interner.intern("kotlinx"), interner.intern("cinterop")]
        let cPointerFQName = cinteropPackage + [interner.intern("CPointer")]
        guard key.ownerFQName == cPointerFQName,
              ["plus", "set"].contains(interner.resolve(key.name)),
              let signature = symbols.functionSignature(for: symbol.id),
              let receiverType = signature.receiverType,
              receiverOwnerFQName(
                  for: receiverType,
                  symbols: symbols,
                  types: types,
                  interner: interner
              ) == cPointerFQName
        else {
            return false
        }

        // Concrete rows now have an exact post-header ownership and
        // distinctness proof. Do not hide a true same-signature duplicate
        // merely because its receiver erases to the same CPointer owner.
        if signature.typeParameterSymbols.isEmpty,
           symbol.flags.contains(.operatorFunction),
           symbols.externalLinkName(for: symbol.id)?.isEmpty == false {
            return hasOnlyDistinctLinkedConcreteOperatorOverloads(symbol.id, symbols: symbols,
                types: types, sourceManager: sourceManager, use: .bundledOverlapWarning)
        }

        // Generic pointer-array bootstrap and unlinked/non-operator cases
        // retain the existing compatibility exemption.
        let sourceFunctionFQName = cinteropPackage + [key.name]
        return symbols.lookupAll(fqName: sourceFunctionFQName).contains { candidateID in
            guard let candidate = symbols.symbol(candidateID),
                  candidate.kind == .function,
                  !candidate.flags.contains(.synthetic),
                  candidate.fqName == sourceFunctionFQName,
                  let candidateSignature = symbols.functionSignature(for: candidateID),
                  let candidateReceiver = candidateSignature.receiverType,
                  receiverOwnerFQName(
                      for: candidateReceiver,
                      symbols: symbols,
                      types: types,
                      interner: interner
                  ) == cPointerFQName
            else {
                return false
            }
            return true
        }
    }

    // The member key folds concrete extension receiver arguments to their
    // nominal owner. Only suppress its warning when *all* actual source
    // competitors have distinct fully concrete invariant receiver types.
    private static func isDistinctLinkedConcreteExtensionOverload(
        _ symbol: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem,
        sourceManager: SourceManager?
    ) -> Bool {
        guard symbol.kind == .function, symbol.declSite == nil,
              symbols.externalLinkName(for: symbol.id)?.isEmpty == false,
              let signature = symbols.functionSignature(for: symbol.id),
              signature.typeParameterSymbols.isEmpty,
              let receiver = signature.receiverType,
              let owner = symbols.parentSymbol(for: symbol.id),
              symbols.symbol(owner)?.kind == .package
        else { return false }
        let sourceOverloads = symbols.lookupAll(fqName: symbol.fqName).filter { id in
            guard id != symbol.id, let candidate = symbols.symbol(id), candidate.kind == .function,
                  candidate.declSite.map({ sourceManager?.origin(of: $0.start.file)?.isBundledStdlib == true }) == true
            else { return false }
            return true
        }
        return !sourceOverloads.isEmpty && sourceOverloads.allSatisfy { id in
            guard let other = symbols.functionSignature(for: id),
                  other.typeParameterSymbols.isEmpty, let otherReceiver = other.receiverType
            else { return false }
            return types.areDistinctConcreteInvariantExtensionReceivers(receiver, otherReceiver)
        }
    }

    // A partial bundled interface can own one concrete overload while an older
    // library/bare fallback supplies another. Name and arity alone cannot make
    // these two distinct signatures duplicates, even when they share an ABI.
    private func isDistinctAuthoredLinkedMemberOverload(
        _ symbol: SemanticSymbol, key: BundledMemberKey, symbols: SymbolTable, sourceManager: SourceManager?
    ) -> Bool {
        guard symbol.kind == .function, symbol.declSite == nil,
              let owner = symbols.parentSymbol(for: symbol.id), symbols.symbol(owner)?.kind == .class,
              let fallback = symbols.functionSignature(for: symbol.id),
              fallback.typeParameterSymbols.isEmpty, fallback.contextReceiverTypes.isEmpty,
              fallback.contextParameterTypes.isEmpty, !fallback.isSuspend,
              !fallback.valueParameterHasDefaultValues.contains(true), !fallback.valueParameterIsVararg.contains(true),
              let fallbackLink = symbols.externalLinkName(for: symbol.id), !fallbackLink.isEmpty
        else { return false }
        let ordinary = symbols.lookupAll(fqName: symbol.fqName).filter { id in
            guard id != symbol.id, let declaration = symbols.symbol(id), declaration.kind == .function,
                  !symbols.isSyntheticStubSymbol(id), symbols.parentSymbol(for: id) == owner,
                  let signature = symbols.functionSignature(for: id)
            else { return false }
            return signature.parameterTypes.count == key.arity
        }
        return !ordinary.isEmpty && ordinary.allSatisfy { id in
            guard let declaration = symbols.symbol(id), let site = declaration.declSite,
                  sourceManager?.hasBundledDeclarationAuthority(for: site.start.file) == true,
                  let signature = symbols.functionSignature(for: id), let link = symbols.externalLinkName(for: id), !link.isEmpty,
                  !declaration.flags.contains(.memberExtension), signature.receiverType == fallback.receiverType,
                  signature.typeParameterSymbols.isEmpty, signature.contextReceiverTypes.isEmpty,
                  signature.contextParameterTypes.isEmpty, !signature.isSuspend,
                  !signature.valueParameterHasDefaultValues.contains(true), !signature.valueParameterIsVararg.contains(true),
                  signature.parameterTypes != fallback.parameterTypes
            else { return false }
            let names = signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name }
            return linkedConcreteMembers.contains { shape, sites in
                sites.count == 1 && sites.contains(site)
                    && shape.ownerFQName == key.ownerFQName && shape.name == key.name
                    && shape.parameters.map(\.name) == names && shape.link == link
            }
        }
    }

    /// A real imported Java class can share an owner and arity with a
    /// synthetic compatibility overload without duplicating its signature.
    /// Require actual classfile provenance and disjoint concrete argument
    /// types; unknown, equal or overlapping alternatives remain diagnostic.
    private static func isDistinctImportedClassfileMemberOverload(
        _ symbol: SemanticSymbol, key: BundledMemberKey, symbols: SymbolTable,
        types: TypeSystem, sourceManager: SourceManager?
    ) -> Bool {
        guard symbol.kind == .function, symbol.declSite == nil,
              let owner = symbols.parentSymbol(for: symbol.id),
              symbols.symbol(owner)?.kind == .class,
              let ownerFile = symbols.sourceFileID(for: owner),
              sourceManager?.jvmProvenance(of: ownerFile) == .importedClassfile,
              let fallback = symbols.functionSignature(for: symbol.id),
              let receiver = fallback.receiverType,
              case let .classType(receiverNominal) = types.kind(of: types.makeNonNullable(receiver)),
              receiverNominal.classSymbol == owner,
              fallback.parameterTypes.count == key.arity,
              !symbol.flags.contains(.memberExtension),
              fallback.typeParameterSymbols.isEmpty, fallback.contextReceiverTypes.isEmpty,
              fallback.contextParameterTypes.isEmpty, !fallback.isSuspend,
              !fallback.valueParameterHasDefaultValues.contains(true), !fallback.valueParameterIsVararg.contains(true),
              symbols.externalLinkName(for: symbol.id)?.isEmpty == false
        else { return false }

        func concrete(_ type: TypeID) -> Bool {
            switch types.kind(of: types.makeNonNullable(type)) {
            case .primitive: return true
            case let .classType(nominal):
                guard let declaration = symbols.symbol(nominal.classSymbol),
                      declaration.kind == .class || declaration.kind == .interface,
                      nominal.enclosingTypeArgs.isEmpty,
                      types.nominalTypeParameterSymbols(for: nominal.classSymbol).count == nominal.args.count
                else { return false }
                return nominal.args.allSatisfy { argument in
                    switch argument {
                    case let .invariant(inner), let .in(inner), let .out(inner): return concrete(inner)
                    case .star: return false
                    }
                }
            default: return false
            }
        }
        guard concrete(receiver), fallback.parameterTypes.allSatisfy(concrete) else { return false }
        func finalConcrete(_ type: TypeID) -> Bool {
            switch types.kind(of: types.makeNonNullable(type)) {
            case .primitive: return true
            case let .classType(nominal):
                guard let declaration = symbols.symbol(nominal.classSymbol),
                      declaration.kind == .class,
                      nominal.args.isEmpty else { return false }
                return !declaration.flags.contains(.openType)
                    && !declaration.flags.contains(.abstractType)
                    && !declaration.flags.contains(.sealedType)
            default: return false
            }
        }
        func distinctRoots(_ lhs: TypeID, _ rhs: TypeID) -> Bool {
            switch (types.kind(of: lhs), types.kind(of: rhs)) {
            case let (.primitive(left, _), .primitive(right, _)):
                return left != right
            case let (.classType(left), .classType(right)):
                guard left.classSymbol != right.classSymbol else { return false }
                let leftClosure = types.nominalSupertypeClosure(for: left.classSymbol)
                let rightClosure = types.nominalSupertypeClosure(for: right.classSymbol)
                return !leftClosure.symbols.contains(right.classSymbol)
                    && !rightClosure.symbols.contains(left.classSymbol)
                    && !leftClosure.linkedTargets.contains(right.classSymbol)
                    && !rightClosure.linkedTargets.contains(left.classSymbol)
            case (.primitive, .classType), (.classType, .primitive):
                return true
            default: return false
            }
        }
        let ordinary = symbols.lookupAll(fqName: symbol.fqName).filter { id in
            guard id != symbol.id, let declaration = symbols.symbol(id), declaration.kind == .function,
                  !symbols.isSyntheticStubSymbol(id), symbols.parentSymbol(for: id) == owner,
                  let signature = symbols.functionSignature(for: id)
            else { return false }
            return signature.parameterTypes.count == key.arity
        }
        return !ordinary.isEmpty && ordinary.allSatisfy { id in
            guard let declaration = symbols.symbol(id), let site = declaration.declSite,
                  site.start.file == ownerFile,
                  sourceManager?.jvmProvenance(of: site.start.file) == .importedClassfile,
                  let signature = symbols.functionSignature(for: id),
                  let ordinaryReceiver = signature.receiverType,
                  types.makeNonNullable(ordinaryReceiver) == types.makeNonNullable(receiver),
                  case let .classType(ordinaryNominal) = types.kind(of: types.makeNonNullable(ordinaryReceiver)),
                  ordinaryNominal.classSymbol == owner,
                  !declaration.flags.contains(.memberExtension),
                  signature.typeParameterSymbols.isEmpty, signature.contextReceiverTypes.isEmpty,
                  signature.contextParameterTypes.isEmpty, !signature.isSuspend,
                  !signature.valueParameterHasDefaultValues.contains(true), !signature.valueParameterIsVararg.contains(true),
                  signature.parameterTypes.allSatisfy(concrete)
            else { return false }
            return zip(fallback.parameterTypes, signature.parameterTypes).contains { lhs, rhs in
                let left = types.makeNonNullable(lhs), right = types.makeNonNullable(rhs)
                // A final concrete type cannot acquire another interface
                // through subclassing. Two open/interface roots are not a
                // disjointness proof, even if neither subtypes the other.
                return (types.nullability(of: lhs) == .nonNull || types.nullability(of: rhs) == .nonNull)
                    && (finalConcrete(left) || finalConcrete(right))
                    && distinctRoots(left, right)
                    && !types.isSubtype(left, right) && !types.isSubtype(right, left)
            }
        }
    }

    private static func isDistinctLinkedInterfaceOverload(
        _ symbol: SemanticSymbol,
        symbols: SymbolTable,
        sourceManager: SourceManager?
    ) -> Bool {
        guard symbol.kind == .function, symbol.declSite == nil,
              let owner = symbols.parentSymbol(for: symbol.id),
              symbols.symbol(owner)?.kind == .interface,
              let fallback = symbols.functionSignature(for: symbol.id),
              fallback.typeParameterSymbols.isEmpty, fallback.contextReceiverTypes.isEmpty,
              fallback.contextParameterTypes.isEmpty,
              let link = symbols.externalLinkName(for: symbol.id), !link.isEmpty
        else { return false }

        let ordinary = symbols.lookupAll(fqName: symbol.fqName).filter { id in
            guard id != symbol.id, let candidate = symbols.symbol(id), candidate.kind == .function,
                  !symbols.isSyntheticStubSymbol(id), symbols.parentSymbol(for: id) == owner
            else { return false }
            return symbols.isImportedStdlibSymbol(id)
                || (candidate.declSite.map { sourceManager?.origin(of: $0.start.file)?.isBundledStdlib == true } ?? false)
        }
        return !ordinary.isEmpty && ordinary.allSatisfy { id in
            guard let signature = symbols.functionSignature(for: id),
                  symbols.externalLinkName(for: id) == link
            else { return false }
            return signature.receiverType == fallback.receiverType
                && signature.returnType == fallback.returnType
                && signature.parameterTypes.count == fallback.parameterTypes.count
                && signature.parameterTypes != fallback.parameterTypes
                && signature.typeParameterSymbols.isEmpty
                && signature.contextReceiverTypes.isEmpty && signature.contextParameterTypes.isEmpty
                && signature.isSuspend == fallback.isSuspend && signature.canThrow == fallback.canThrow
                && signature.valueParameterHasDefaultValues == fallback.valueParameterHasDefaultValues
                && signature.valueParameterIsVararg == fallback.valueParameterIsVararg
        }
    }

    private static func isSyntheticAliasForSourceBackedMember(
        _ symbol: SemanticSymbol,
        symbols: SymbolTable
    ) -> Bool {
        guard symbol.kind == .function,
              symbol.declSite == nil,
              let parentSymbol = symbols.parentSymbol(for: symbol.id),
              let signature = symbols.functionSignature(for: symbol.id),
              let externalLinkName = symbols.externalLinkName(for: symbol.id),
              !externalLinkName.isEmpty
        else {
            return false
        }

        return symbols.lookupByShortName(symbol.name).contains { candidateID in
            guard let candidate = symbols.symbol(candidateID),
                  candidate.id != symbol.id,
                  candidate.kind == .function,
                  !candidate.flags.contains(.synthetic),
                  candidate.declSite != nil,
                  candidate.name == symbol.name,
                  candidate.fqName != symbol.fqName,
                  symbols.parentSymbol(for: candidate.id) == parentSymbol,
                  symbols.functionSignature(for: candidate.id) == signature,
                  symbols.externalLinkName(for: candidate.id) == externalLinkName
            else {
                return false
            }
            return true
        }
    }

    private static func isSyntheticAliasForSourceBackedProperty(
        _ symbol: SemanticSymbol,
        key: BundledMemberKey,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> Bool {
        guard symbol.kind == .property,
              symbol.flags.contains(.synthetic)
        else {
            return false
        }
        return symbols.lookupByShortName(symbol.name).contains { candidateID in
            guard let candidate = symbols.symbol(candidateID),
                  candidate.id != symbol.id,
                  candidate.kind == .property,
                  symbols.isSourceBackedSymbol(candidate.id),
                  candidate.name == symbol.name,
                  candidate.fqName != symbol.fqName,
                  let candidateKey = memberKey(
                      for: candidate,
                      symbolID: candidate.id,
                      symbols: symbols,
                      types: types,
                      interner: interner
                  )
            else {
                return false
            }
            return candidateKey == key
        }
    }

    private static func isSyntheticJoinToTransformOverload(
        _ symbolID: SymbolID,
        key: BundledMemberKey,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> Bool {
        let name = interner.resolve(key.name)
        guard name == "joinTo" || name == "joinToString" else {
            return false
        }
        guard let signature = symbols.functionSignature(for: symbolID) else {
            return false
        }
        return signature.parameterTypes.contains { paramType in
            if case .functionType = types.kind(of: types.makeNonNullable(paramType)) {
                return true
            }
            return false
        }
    }

    private static func isSyntheticMutableListCollectionOverload(
        _ symbolID: SymbolID,
        key: BundledMemberKey,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> Bool {
        let mutableListFQName = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("MutableList"),
        ]
        guard key.ownerFQName == mutableListFQName,
              key.arity == 1,
              interner.resolve(key.name) == "removeAll" || interner.resolve(key.name) == "retainAll",
              let signature = symbols.functionSignature(for: symbolID),
              let parameterType = signature.parameterTypes.first,
              case let .classType(parameterClass) = types.kind(of: types.makeNonNullable(parameterType)),
              let parameterSymbol = symbols.symbol(parameterClass.classSymbol)
        else {
            return false
        }
        let collectionFQName = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Collection"),
        ]
        return parameterSymbol.fqName == collectionFQName
    }

    private static func buildKeys(
        ast: ASTModule,
        sourceManager: SourceManager,
        interner: StringInterner,
        extraFiles: Set<FileID> = []
    ) -> (Set<BundledMemberKey>, Set<BundledMemberKey>, Set<BundledLinkedConcreteExtensionSignature>) {
        let bundledFileIDs = bundledFileIDs(in: sourceManager).union(extraFiles)
        guard !bundledFileIDs.isEmpty else {
            return ([], [], [])
        }
        let bundledFiles = ast.sortedFiles.filter {
            bundledFileIDs.contains($0.fileID)
        }
        let topLevelNominalNamesByPackage = collectTopLevelNominalNamesByPackage(
            files: bundledFiles,
            ast: ast
        )
        let defaultImportedNameToPackage = defaultImportMap(
            topLevelNominalNamesByPackage: topLevelNominalNamesByPackage,
            interner: interner
        )
        let builtinNames = BuiltinTypeNames(interner: interner)
        let packagesWithStringAlias = Set(bundledFiles.compactMap { file in
            file.topLevelDecls.contains { id in
                guard case let .typeAliasDecl(alias)? = ast.arena.decl(id) else { return false }
                return alias.name == builtinNames.string
            } ? file.packageFQName : nil
        })

        var keys: Set<BundledMemberKey> = []
        var extensions: Set<BundledMemberKey> = []
        var linkedExtensions: Set<BundledLinkedConcreteExtensionSignature> = []
        for file in bundledFiles {
            let topLevelNominalNames = topLevelNominalNamesByPackage[file.packageFQName] ?? []
            // The dedicated String representation is still kotlin.String.
            // Respect the same-file explicit import and package classifier
            // before claiming a bare String receiver as a built-in.
            let importedString = file.imports.first {
                !$0.isWildcard && ($0.alias ?? $0.path.last) == builtinNames.string
            }?.path
            let bareStringOwner = importedString ?? (
                topLevelNominalNames.contains(builtinNames.string) || packagesWithStringAlias.contains(file.packageFQName)
                    ? file.packageFQName + [builtinNames.string]
                    : [interner.intern("kotlin"), builtinNames.string]
            )
            var importedNameToPackage = defaultImportedNameToPackage
            for importDecl in file.imports where !importDecl.isWildcard && importDecl.alias == nil {
                if let name = importDecl.path.last {
                    importedNameToPackage[name] = Array(importDecl.path.dropLast())
                }
            }
            for declID in file.topLevelDecls {
                // Never let includeUserSources grant ownership of reserved
                // external ABI declarations to a user file.
                if sourceManager.origin(of: file.fileID)?.isBundledStdlib == true,
                   let signature = BundledLinkedConcreteExtensionSignature(
                       declaration: declID, packageFQName: file.packageFQName, ast: ast
                   ) {
                    linkedExtensions.insert(signature)
                }
                collectBundledTopLevelDecl(
                    declID: declID,
                    packageFQName: file.packageFQName,
                    topLevelNominalNames: topLevelNominalNames,
                    defaultImportedNameToPackage: importedNameToPackage,
                    bareStringOwner: bareStringOwner,
                    ast: ast,
                    builtinNames: builtinNames,
                    interner: interner,
                    keys: &keys,
                    topLevelFunctionExtensions: &extensions
                )
            }
        }
        return (keys, extensions, linkedExtensions)
    }

    private static func buildFromSymbols(
        symbols: SymbolTable,
        types: TypeSystem,
        sourceManager: SourceManager,
        interner: StringInterner?
    ) -> BundledDeclarationIndex {
        let bundledFileIDs = bundledFileIDs(in: sourceManager)
        guard !bundledFileIDs.isEmpty else {
            return .empty
        }

        var keys: Set<BundledMemberKey> = []
        for symbol in symbols.allSymbols() {
            guard !symbol.flags.contains(.synthetic) else { continue }
            let fileID = symbols.sourceFileID(for: symbol.id) ?? symbol.declSite?.start.file
            guard let fileID,
                  bundledFileIDs.contains(fileID)
            else {
                continue
            }
            guard let key = makeMemberKey(
                for: symbol,
                symbolID: symbol.id,
                symbols: symbols,
                types: types,
                interner: interner
            )
            else {
                continue
            }
            keys.insert(key)
        }

        return BundledDeclarationIndex(keys: keys)
    }

    private static func buildNominalFQNames(
        ast: ASTModule,
        sourceManager: SourceManager,
        interner: StringInterner,
        extraFiles: Set<FileID> = []
    ) -> Set<[InternedString]> {
        let bundledFileIDs = bundledFileIDs(in: sourceManager).union(extraFiles)
        guard !bundledFileIDs.isEmpty else {
            return []
        }

        var fqNames: Set<[InternedString]> = []
        for file in ast.sortedFiles where bundledFileIDs.contains(file.fileID) {
            var pending = file.topLevelDecls.map { ($0, file.packageFQName) }
            while let (declID, owner) = pending.popLast() {
                guard let decl = ast.arena.decl(declID) else { continue }
                let name: InternedString
                let nested: [DeclID]
                switch decl {
                case let .classDecl(declaration):
                    name = declaration.name
                    nested = declaration.nestedClasses + declaration.nestedObjects
                        + (declaration.companionObject.map { [$0] } ?? [])
                case let .interfaceDecl(declaration):
                    name = declaration.name
                    nested = declaration.nestedClasses + declaration.nestedObjects
                        + (declaration.companionObject.map { [$0] } ?? [])
                case let .objectDecl(declaration):
                    name = bundledObjectOwnerName(declaration, interner: interner)
                    nested = declaration.nestedClasses + declaration.nestedObjects
                default:
                    continue
                }
                let fqName = owner + [name]
                fqNames.insert(fqName)
                pending.append(contentsOf: nested.map { ($0, fqName) })
            }
        }
        return fqNames
    }

    private static func makeMemberKey(
        for symbol: SemanticSymbol,
        symbolID: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner?
    ) -> BundledMemberKey? {
        // Imported index shells carry arity and receiver-owner shape in the
        // compact v2 index. Answering from it keeps arity-key scans (the
        // retained-overlap gates below walk `allSymbols()`) from forcing a
        // declaration-body materialization per candidate.
        if let indexShape = symbols.importedMemberIndexShape(for: symbolID) {
            let owner = indexShape.receiverOwnerFQName ?? Array(symbol.fqName.dropLast())
            return BundledMemberKey(ownerFQName: owner, name: symbol.name, arity: indexShape.arity)
        }
        let arity: Int
        let receiverType: TypeID?
        switch symbol.kind {
        case .function:
            guard let signature = symbols.functionSignature(for: symbolID) else {
                return nil
            }
            arity = signature.parameterTypes.count
            receiverType = signature.receiverType
        case .constructor:
            // Source-backed constructors must keep suppressing their synthetic
            // counterparts when the index is rebuilt from imported stdlib
            // symbols (e.g. `kotlin.concurrent.AtomicReference(value)`), since
            // residual registration runs before the artifact's own keys merge.
            guard let signature = symbols.functionSignature(for: symbolID) else {
                return nil
            }
            arity = signature.parameterTypes.count
            receiverType = nil
        case .property, .field:
            arity = 0
            receiverType = symbols.extensionPropertyReceiverType(for: symbolID)
        default:
            return nil
        }

        let declaredOwnerFQName = ownerFQName(for: symbol, symbolID: symbolID, symbols: symbols)
        let owner = ownerFQName(
            declaredOwnerFQName: declaredOwnerFQName,
            receiverType: receiverType,
            symbols: symbols,
            types: types,
            interner: interner
        ) ?? declaredOwnerFQName
        return BundledMemberKey(ownerFQName: owner, name: symbol.name, arity: arity)
    }

    private static func ownerFQName(
        declaredOwnerFQName: [InternedString],
        receiverType: TypeID?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner?
    ) -> [InternedString]? {
        if let receiverType,
           let receiverOwner = receiverOwnerFQName(
               for: receiverType,
               symbols: symbols,
               types: types,
               interner: interner
           )
        {
            return receiverOwner
        }
        return declaredOwnerFQName
    }

    static func receiverOwnerFQName(
        for receiverType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> [InternedString]? {
        receiverOwnerFQName(
            for: receiverType,
            symbols: symbols,
            types: types,
            interner: Optional(interner)
        )
    }

    private static func receiverOwnerFQName(
        for receiverType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner?
    ) -> [InternedString]? {
        let nonNullType = types.makeNonNullable(receiverType)
        switch types.kind(of: nonNullType) {
        case let .classType(classType):
            return symbols.symbol(classType.classSymbol)?.fqName
        case .kClassType:
            // `KClass<T>` receivers (e.g. `T::class` expressions) use the
            // dedicated `.kClassType` representation rather than an ordinary
            // `.classType` wrapping the `KClass` interface symbol. Extensions
            // declared with a `KClass<...>` receiver (bundled stdlib Kotlin
            // source under Sources/CompilerCore/Stdlib/kotlin/reflect/) must
            // resolve to the same owner FQName as the `KClass` interface
            // symbol so member-call candidate lookup (which keys off
            // ownerFQName + memberName) finds them.
            guard let kClassSymbol = types.kClassInterfaceSymbol else {
                return nil
            }
            return symbols.symbol(kClassSymbol)?.fqName
        case .stringStruct:
            guard let interner else { return nil }
            return [interner.intern("kotlin"), BuiltinTypeNames(interner: interner).string]
        case let .primitive(primitive, _):
            guard let interner else {
                return nil
            }
            return [interner.intern("kotlin"), interner.intern(primitive.kotlinName)]
        case let .intersection(parts):
            for part in parts {
                if let owner = receiverOwnerFQName(
                    for: part,
                    symbols: symbols,
                    types: types,
                    interner: interner
                ) {
                    return owner
                }
            }
            return nil
        default:
            return nil
        }
    }

    private static func ownerFQName(
        for symbol: SemanticSymbol,
        symbolID: SymbolID,
        symbols: SymbolTable
    ) -> [InternedString] {
        if let parent = symbols.parentSymbol(for: symbolID),
           let parentSymbol = symbols.symbol(parent)
        {
            return parentSymbol.fqName
        }
        return Array(symbol.fqName.dropLast())
    }

    private static func bundledFileIDs(in sourceManager: SourceManager) -> Set<FileID> {
        Set(sourceManager.fileIDs().filter { sourceManager.origin(of: $0)?.isBundledStdlib == true })
    }

    private static func collectBundledTopLevelDecl(
        declID: DeclID,
        packageFQName: [InternedString],
        topLevelNominalNames: Set<InternedString>,
        defaultImportedNameToPackage: [InternedString: [InternedString]],
        bareStringOwner: [InternedString]?,
        ast: ASTModule,
        builtinNames: BuiltinTypeNames,
        interner: StringInterner,
        keys: inout Set<BundledMemberKey>,
        topLevelFunctionExtensions: inout Set<BundledMemberKey>
    ) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }

        func resolvedOwner(receiver: TypeRefID?, typeParams: [TypeParamDecl]) -> [InternedString]? {
            guard let receiver else { return packageFQName }
            guard let receiverType = ast.arena.typeRef(receiver) else { return nil }
            return fqName(
                for: receiverType,
                relativeTo: packageFQName,
                topLevelNominalNames: topLevelNominalNames,
                defaultImportedNameToPackage: defaultImportedNameToPackage,
                bareStringOwner: typeParams.contains { $0.name == builtinNames.string } ? nil : bareStringOwner,
                ast: ast,
                builtinNames: builtinNames,
                interner: interner
            )
        }

        switch decl {
        case let .funDecl(funDecl):
            guard let ownerFQName = resolvedOwner(receiver: funDecl.receiverType, typeParams: funDecl.typeParams) else {
                return
            }
            let key = BundledMemberKey(
                ownerFQName: ownerFQName,
                name: funDecl.name,
                arity: funDecl.valueParams.count
            )
            keys.insert(key)
            if funDecl.receiverType != nil {
                topLevelFunctionExtensions.insert(key)
            }

        case let .propertyDecl(propertyDecl):
            guard let ownerFQName = resolvedOwner(receiver: propertyDecl.receiverType, typeParams: propertyDecl.typeParams) else {
                return
            }
            keys.insert(
                BundledMemberKey(
                    ownerFQName: ownerFQName,
                    name: propertyDecl.name,
                    arity: 0
                )
            )

        default:
            collectBundledNominalDecl(
                decl, ownerFQName: packageFQName, ast: ast, interner: interner, keys: &keys
            )
        }
    }

    private static func bundledConstructorArities(of classDecl: ClassDecl) -> [Int] {
        var arities = classDecl.secondaryConstructors.map { $0.valueParams.count }
        if classDecl.hasPrimaryConstructorSyntax {
            arities.append(classDecl.primaryConstructorParams.count)
        }
        return arities
    }

    private static func collectBundledNominalMembers(
        memberFunctions: [DeclID],
        memberProperties: [DeclID],
        nestedClasses: [DeclID],
        nestedObjects: [DeclID],
        companionObject: DeclID?,
        constructorArities: [Int],
        ownerFQName: [InternedString],
        ast: ASTModule,
        interner: StringInterner,
        keys: inout Set<BundledMemberKey>
    ) {
        let constructorName = interner.intern("<init>")
        for arity in constructorArities {
            keys.insert(
                BundledMemberKey(
                    ownerFQName: ownerFQName,
                    name: constructorName,
                    arity: arity
                )
            )
        }
        for declID in memberFunctions {
            guard let decl = ast.arena.decl(declID),
                  case let .funDecl(funDecl) = decl
            else {
                continue
            }
            keys.insert(
                BundledMemberKey(
                    ownerFQName: ownerFQName,
                    name: funDecl.name,
                    arity: funDecl.valueParams.count
                )
            )
        }

        for declID in memberProperties {
            guard let decl = ast.arena.decl(declID),
                  case let .propertyDecl(propertyDecl) = decl
            else {
                continue
            }
            keys.insert(
                BundledMemberKey(
                    ownerFQName: ownerFQName,
                    name: propertyDecl.name,
                    arity: 0
                )
            )
        }

        for declID in nestedClasses + nestedObjects {
            collectBundledNestedDecl(
                declID: declID,
                ownerFQName: ownerFQName,
                ast: ast,
                interner: interner,
                keys: &keys
            )
        }

        if let companionObject {
            collectBundledNestedDecl(
                declID: companionObject,
                ownerFQName: ownerFQName,
                ast: ast,
                interner: interner,
                keys: &keys
            )
        }
    }

    private static func collectBundledNestedDecl(
        declID: DeclID,
        ownerFQName: [InternedString],
        ast: ASTModule,
        interner: StringInterner,
        keys: inout Set<BundledMemberKey>
    ) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }

        collectBundledNominalDecl(decl, ownerFQName: ownerFQName, ast: ast, interner: interner, keys: &keys)
    }

    private static func collectBundledNominalDecl(
        _ decl: Decl,
        ownerFQName: [InternedString],
        ast: ASTModule,
        interner: StringInterner,
        keys: inout Set<BundledMemberKey>
    ) {
        switch decl {
        case let .classDecl(classDecl):
            collectBundledNominalMembers(
                memberFunctions: classDecl.memberFunctions,
                memberProperties: classDecl.memberProperties,
                nestedClasses: classDecl.nestedClasses,
                nestedObjects: classDecl.nestedObjects,
                companionObject: classDecl.companionObject,
                constructorArities: bundledConstructorArities(of: classDecl),
                ownerFQName: ownerFQName + [classDecl.name],
                ast: ast,
                interner: interner,
                keys: &keys
            )
        case let .interfaceDecl(interfaceDecl):
            collectBundledNominalMembers(
                memberFunctions: interfaceDecl.memberFunctions,
                memberProperties: interfaceDecl.memberProperties,
                nestedClasses: interfaceDecl.nestedClasses,
                nestedObjects: interfaceDecl.nestedObjects,
                companionObject: interfaceDecl.companionObject,
                constructorArities: [],
                ownerFQName: ownerFQName + [interfaceDecl.name],
                ast: ast,
                interner: interner,
                keys: &keys
            )
        case let .objectDecl(objectDecl):
            collectBundledNominalMembers(
                memberFunctions: objectDecl.memberFunctions,
                memberProperties: objectDecl.memberProperties,
                nestedClasses: objectDecl.nestedClasses,
                nestedObjects: objectDecl.nestedObjects,
                companionObject: nil,
                constructorArities: [],
                ownerFQName: ownerFQName + [bundledObjectOwnerName(objectDecl, interner: interner)],
                ast: ast,
                interner: interner,
                keys: &keys
            )
        default:
            break
        }
    }

    private static func fqName(
        for typeRef: TypeRef,
        relativeTo packageFQName: [InternedString],
        topLevelNominalNames: Set<InternedString>,
        defaultImportedNameToPackage: [InternedString: [InternedString]],
        bareStringOwner: [InternedString]?,
        ast: ASTModule,
        builtinNames: BuiltinTypeNames,
        interner: StringInterner
    ) -> [InternedString]? {
        switch typeRef {
        case .named, .qualifiedNamed:
            guard let path = typeRef.namedType?.path else {
                return nil
            }
            guard let first = path.first else {
                return nil
            }
            if path.count == 1, first == builtinNames.string {
                return bareStringOwner
            }
            if pathStarts(with: path, prefix: packageFQName) {
                return path
            }
            // Single-segment names normally resolve relative to the current
            // bundled package (e.g. `Duration.foo()` inside kotlin.time), but
            // built-in root types (Int, Long, ...) and Kotlin's default-imported
            // top-level declarations (List, Sequence, ...) live under specific
            // packages regardless of which subpackage references them. Without
            // these checks, bundled extension declarations are keyed under the
            // wrong owner and the KSP-002 skip guard misses them.
            if path.count == 1, isBuiltinRootTypeName(first, builtinNames: builtinNames) {
                return [interner.intern("kotlin"), first]
            }
            if path.count == 1, let defaultPackage = defaultImportedNameToPackage[first] {
                return defaultPackage + path
            }
            // Nested types of default-imported top-level nominals (e.g.
            // CharProgression.Companion) must keep their default package prefix
            // so bundled companion-object extensions are keyed under the real owner.
            if path.count > 1, let defaultPackage = defaultImportedNameToPackage[first] {
                return defaultPackage + path
            }
            if path.count == 1 || topLevelNominalNames.contains(first) {
                return packageFQName + path
            }
            return path
        case let .annotated(base, _):
            guard let baseRef = ast.arena.typeRef(base) else {
                return nil
            }
            return fqName(
                for: baseRef,
                relativeTo: packageFQName,
                topLevelNominalNames: topLevelNominalNames,
                defaultImportedNameToPackage: defaultImportedNameToPackage,
                bareStringOwner: bareStringOwner,
                ast: ast,
                builtinNames: builtinNames,
                interner: interner
            )
        case .functionType, .intersection:
            return nil
        }
    }

    /// True when `name` is one of the primitive types that live directly
    /// under the `kotlin` package (Int, Long, Double, ...), matching the
    /// `.primitive` case that `receiverOwnerFQName(for:symbols:types:interner:)`
    /// resolves once a `TypeID` is available. Keeping the two in sync is what
    /// makes the `shouldSkipRegistration` key lookup find bundled source
    /// declarations.
    ///
    /// String is handled separately because its structural type has a
    /// canonical owner but an unqualified name can resolve to a shadowing
    /// classifier. Any/Unit/Nothing are not changed by this mapping.
    private static func isBuiltinRootTypeName(_ name: InternedString, builtinNames: BuiltinTypeNames) -> Bool {
        builtinNames.primitiveType(for: name) != nil
    }

    private static func collectTopLevelNominalNamesByPackage(
        files: [ASTFile],
        ast: ASTModule
    ) -> [[InternedString]: Set<InternedString>] {
        var namesByPackage: [[InternedString]: Set<InternedString>] = [:]
        for file in files {
            for declID in file.topLevelDecls {
                guard let name = topLevelNominalName(declID: declID, ast: ast) else {
                    continue
                }
                namesByPackage[file.packageFQName, default: Set<InternedString>()].insert(name)
            }
        }
        return namesByPackage
    }

    private static func topLevelNominalName(declID: DeclID, ast: ASTModule) -> InternedString? {
        guard let decl = ast.arena.decl(declID) else {
            return nil
        }
        switch decl {
        case let .classDecl(classDecl):
            return classDecl.name
        case let .interfaceDecl(interfaceDecl):
            return interfaceDecl.name
        case let .objectDecl(objectDecl):
            return objectDecl.name
        default:
            return nil
        }
    }

    private static func defaultImportMap(
        topLevelNominalNamesByPackage: [[InternedString]: Set<InternedString>],
        interner: StringInterner
    ) -> [InternedString: [InternedString]] {
        let kotlin = interner.intern("kotlin")
        let collections = interner.intern("collections")
        let sequences = interner.intern("sequences")
        let ranges = interner.intern("ranges")
        let text = interner.intern("text")
        let io = interner.intern("io")
        let native = interner.intern("native")

        let defaultImportPackages: [[InternedString]] = [
            [kotlin, collections],
            [kotlin, sequences],
            [kotlin, ranges],
            [kotlin, text],
            [kotlin, io],
            [kotlin],
            [kotlin, interner.intern("jvm")],
            [kotlin, native],
            [interner.intern("java"), interner.intern("lang")],
        ]

        // Compiler-provided synthetic types that are default-imported but not
        // declared in bundled .kt files. These must resolve to the same FQ name
        // as the symbol created later by HeaderHelpers so the KSP-002 skip guard
        // matches. Source-defined names take precedence below.
        let synthesizedNamesByPackage: [([InternedString], [String])] = [
            ([kotlin, collections], [
                "Iterable", "MutableIterable",
                "Collection", "MutableCollection",
                "List", "MutableList",
                "Set", "MutableSet",
                "Map", "MutableMap",
                "Iterator", "MutableIterator",
                "ListIterator", "MutableListIterator",
            ]),
            ([kotlin, sequences], ["Sequence"]),
            ([kotlin, ranges], [
                "ClosedRange", "OpenEndRange",
                "IntRange", "LongRange", "CharRange", "UIntRange", "ULongRange",
                "IntProgression", "LongProgression", "CharProgression",
                "UIntProgression", "ULongProgression",
            ]),
            ([kotlin, text], [
                "Regex", "MatchResult", "MatchGroup",
                "StringBuilder", "Appendable", "CharSequence",
            ]),
            ([kotlin, io], [
                "File", "InputStream", "OutputStream",
            ]),
            ([kotlin], [
                "Array",
                "ByteArray", "ShortArray", "IntArray", "LongArray",
                "FloatArray", "DoubleArray", "CharArray", "BooleanArray",
                "UByteArray", "UShortArray", "UIntArray", "ULongArray",
                "Pair", "Triple", "Result",
                "Throwable", "Exception", "Error", "RuntimeException",
            ]),
        ]

        var map: [InternedString: [InternedString]] = [:]

        for (pkg, names) in synthesizedNamesByPackage {
            for name in names {
                let interned = interner.intern(name)
                if map[interned] == nil {
                    map[interned] = pkg
                }
            }
        }

        for pkg in defaultImportPackages {
            let sourceNames = (topLevelNominalNamesByPackage[pkg] ?? [])
                .sorted { interner.resolve($0) < interner.resolve($1) }
            for name in sourceNames {
                map[name] = pkg
            }
        }

        return map
    }

    private static func pathStarts(with path: [InternedString], prefix: [InternedString]) -> Bool {
        guard path.count >= prefix.count else {
            return false
        }
        for (index, element) in prefix.enumerated() where path[index] != element {
            return false
        }
        return true
    }
}

enum BundledSyntheticStubRegistration {
    private static let bundledIndexKey = "KSwiftK.BundledSyntheticStubRegistration.bundledIndex"
    private static let typesKey = "KSwiftK.BundledSyntheticStubRegistration.types"
    private static let skippedCountKey = "KSwiftK.BundledSyntheticStubRegistration.skippedCount"

    private static var storage: NSMutableDictionary {
        Thread.current.threadDictionary
    }

    static var bundledIndex: BundledDeclarationIndex {
        get { storage[bundledIndexKey] as? BundledDeclarationIndex ?? .empty }
        set { storage[bundledIndexKey] = newValue }
    }

    static var types: TypeSystem? {
        get { storage[typesKey] as? TypeSystem }
        set {
            if let newValue {
                storage[typesKey] = newValue
            } else {
                storage.removeObject(forKey: typesKey)
            }
        }
    }

    static var skippedCount: Int {
        get { storage[skippedCountKey] as? Int ?? 0 }
        set { storage[skippedCountKey] = newValue }
    }

    static func clear() {
        storage.removeObject(forKey: bundledIndexKey)
        storage.removeObject(forKey: typesKey)
        storage.removeObject(forKey: skippedCountKey)
    }

    static func shouldSkipRegistration(
        declaredOwnerFQName: [InternedString],
        receiverType: TypeID?,
        name: InternedString,
        arity: Int,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> Bool {
        let ownerFQName = BundledDeclarationIndex.ownerFQName(
            declaredOwnerFQName: declaredOwnerFQName,
            receiverType: receiverType,
            symbols: symbols,
            types: types,
            interner: interner
        )
        let key = BundledMemberKey(ownerFQName: ownerFQName, name: name, arity: arity)
        guard bundledIndex.contains(key) else {
            return false
        }
        skippedCount += 1
        return true
    }
}
