import Foundation

extension BundledDeclarationIndex {
    static func receiverOwnerSymbol(
        for receiverType: TypeID,
        types: TypeSystem
    ) -> SymbolID? {
        let nonNullType = types.makeNonNullable(receiverType)
        switch types.kind(of: nonNullType) {
        case let .classType(classType):
            return classType.classSymbol
        case .kClassType:
            return types.kClassInterfaceSymbol
        case let .intersection(parts):
            for part in parts {
                if let owner = receiverOwnerSymbol(for: part, types: types) {
                    return owner
                }
            }
            return nil
        default:
            return nil
        }
    }
}

extension DataFlowSemaPhase {
    @discardableResult
    func attachReceiverForMemberLookup(
        _ receiver: SymbolID, to function: SymbolID, symbols: SymbolTable, interner: StringInterner
    ) -> Bool {
        guard let declaration = symbols.symbol(function) else { return false }
        if declaration.flags.contains(.operatorFunction),
           declaration.name == interner.intern("get"),
           let owner = symbols.symbol(receiver),
           !declaration.fqName.dropLast().elementsEqual(owner.fqName) {
            return false
        }
        symbols.setParentSymbol(receiver, for: function)
        return true
    }

    func validateConstPropertyDeclaration(
        _ propertyDecl: PropertyDecl,
        propertySymbol: SymbolID,
        resolvedType: TypeID,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        guard propertyDecl.modifiers.contains(.const) else {
            return
        }

        let plan = LeanParser.constPropertyHeader(
            isVar: propertyDecl.isVar,
            hasGetter: propertyDecl.getter != nil,
            hasInitializer: propertyDecl.initializer != nil,
            annotatedType: propertyDecl.type.map { _ in types.kind(of: resolvedType) }
        )
        if plan.mutableProperty {
            diagnostics.error(
                "KSWIFTK-SEMA-0080",
                "'const' modifier is not applicable to 'var'.",
                range: propertyDecl.range
            )
        }
        if plan.customGetter, let getter = propertyDecl.getter {
            diagnostics.error(
                "KSWIFTK-SEMA-0081",
                "const 'val' cannot have a getter.",
                range: getter.range
            )
        }
        if plan.missingInitializer {
            diagnostics.error(
                "KSWIFTK-SEMA-0081",
                "'const val' must have an initializer.",
                range: propertyDecl.range
            )
        }
        if plan.invalidType {
            diagnostics.error(
                "KSWIFTK-SEMA-0082",
                "'const val' type must be a primitive type or String.",
                range: propertyDecl.range
            )
        }
        // References are evaluated after type checking has bound all
        // initializers to their symbols.
        if let initExpr = propertyDecl.initializer {
            let constCollector = ConstantCollector()
            if let constKind = constCollector.literalConstantExpr(initExpr, ast: ast, interner: interner) {
                symbols.setConstValueExprKind(
                    constCollector.convertConstant(constKind, to: resolvedType, types: types),
                    for: propertySymbol
                )
            }
        }
    }
}

extension DataFlowSemaPhase {
    func registerChannelSendChannelSubtype(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let package = ["kotlinx", "coroutines", "channels"].map(interner.intern)
        // KUU-4072: `Channel` is an interface upstream; accept the synthetic
        // shell in either nominal kind so the no-stdlib path still gets the
        // SendChannel edge (the bundled source declaration carries it
        // directly when stdlib source is present).
        guard let channel = symbols.lookupAll(fqName: package + [interner.intern("Channel")]).first(where: {
            let kind = symbols.symbol($0)?.kind
            return (kind == .class || kind == .interface) && symbols.symbol($0)?.flags.contains(.synthetic) == true
        }),
        let sendChannel = symbols.lookupAll(fqName: package + [interner.intern("SendChannel")]).first(where: {
            symbols.symbol($0)?.kind == .interface
        }) else { return }

        let parameter: SymbolID
        if let existing = types.nominalTypeParameterSymbols(for: channel).first {
            parameter = existing
        } else {
            let name = interner.intern("T")
            parameter = symbols.define(
                kind: .typeParameter, name: name,
                fqName: package + [interner.intern("Channel"), name],
                declSite: nil, visibility: .private, flags: [.synthetic]
            )
            symbols.setParentSymbol(channel, for: parameter)
            types.setNominalTypeParameterSymbols([parameter], for: channel)
            types.setNominalTypeParameterVariances([.invariant], for: channel)
        }
        let elementType = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let arguments: [TypeArg] = [.invariant(elementType)]
        let supertypes = symbols.directSupertypes(for: channel)
        if !supertypes.contains(sendChannel) {
            symbols.setDirectSupertypes(supertypes + [sendChannel], for: channel)
        }
        let nominalSupertypes = types.directNominalSupertypes(for: channel)
        if !nominalSupertypes.contains(sendChannel) {
            types.setNominalDirectSupertypes(nominalSupertypes + [sendChannel], for: channel)
        }
        symbols.setSupertypeTypeArgs(arguments, for: channel, supertype: sendChannel)
        types.setNominalSupertypeTypeArgs(arguments, for: channel, supertype: sendChannel)
    }
}

extension DataFlowSemaPhase {
    func validateConstructorDelegation(
        ast: ASTModule,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine
    ) {
        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .classDecl(classDecl) = decl,
                      !classDecl.secondaryConstructors.isEmpty,
                      let classSymbol = symbols.symbols(atDeclSite: classDecl.range).first(where: { id in
                          guard let sym = symbols.symbol(id) else { return false }
                          return sym.kind == .class || sym.kind == .enumClass || sym.kind == .annotationClass
                      })
                else {
                    continue
                }
                let constructors = classDecl.secondaryConstructors
                let hasSuperclass = symbols.directSupertypes(for: classSymbol).contains {
                    let kind = symbols.symbol($0)?.kind
                    return kind == .class || kind == .enumClass
                }
                guard let plan = LeanParser.constructorDelegationDiagnostics(
                    hasPrimarySyntax: classDecl.hasPrimaryConstructorSyntax,
                    hasSuperclass: hasSuperclass,
                    kinds: constructors.map { $0.delegationCall?.kind }
                ) else {
                    LeanParser.reportUnavailable(diagnostics, at: classDecl.range)
                    return
                }

                for (constructor, diagnostic) in zip(constructors, plan) {
                    switch diagnostic {
                    case .none:
                        continue
                    case .missingSuperclass:
                        diagnostics.error(
                            "KSWIFTK-SEMA-0021",
                            "Cannot delegate to super: class has no superclass.",
                            range: constructor.delegationCall?.range
                        )
                    case .delegationCycle:
                        diagnostics.error(
                            "KSWIFTK-SEMA-0412",
                            "there's a cycle in the delegation calls chain.",
                            range: constructor.delegationCall?.range ?? constructor.range
                        )
                    }
                }
            }
        }
    }
}

extension DataFlowSemaPhase {
    private static let bundledProgressionSourceTypeNames: [String: String] = [
        "__bundled_kotlin/ranges/IntProgression/IntProgression.kt": "IntProgression",
        "__bundled_kotlin/ranges/LongProgression/LongProgression.kt": "LongProgression",
        "__bundled_kotlin/ranges/UIntProgression/Stdlib.kt": "UIntProgression",
        "__bundled_kotlin/ranges/CharProgression/CharProgression.kt": "CharProgression",
    ]

    func reusableSyntheticProgressionSourceCompanionSymbol(
        fqName: [InternedString],
        sourceFileID: FileID,
        ownerSymbol: SymbolID,
        ctx: CompilationContext,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID? {
        guard let typeName = Self.bundledProgressionSourceTypeNames[ctx.sourceManager.path(of: sourceFileID)]
        else {
            return nil
        }
        guard fqName == ["kotlin", "ranges", typeName, "Companion"].map(interner.intern),
              let companionSymbol = symbols.companionObjectSymbol(for: ownerSymbol),
              let companion = symbols.symbol(companionSymbol),
              companion.kind == .object,
              companion.flags.contains(.synthetic),
              companion.fqName == fqName
        else {
            return nil
        }
        return companionSymbol
    }
}

/// Kotlin classes have single inheritance, so a `where` clause combining two or more
/// class-kind upper bounds (as opposed to interfaces) that share no subtype relationship
/// in either direction is unsatisfiable by any concrete type (e.g. `where T : Int, T :
/// String`). Unlike the call-site check (`KSWIFTK-SEMA-BOUND` in Resolution+Inference.swift),
/// which validates that a given type *argument* satisfies a type parameter's bounds, this
/// flags the *declaration* itself as unsatisfiable regardless of how it is ever used.
///
/// This runs as a validation pass *after* `bindInheritanceEdges` rather than inline during
/// header collection: header collection resolves a type parameter's bounds before class
/// inheritance edges are bound, so checking immediately would see every not-yet-linked class
/// pair as unrelated and misfire on ordinary subtype-related bounds (e.g. `where T : Base, T :
/// Derived`). `collectFunctionTypeParameters`/`registerNominalTypeParameters` only record the
/// symbol via `SymbolTable.recordTypeParameterForBoundConflictCheck`; this pass consumes that
/// list once inheritance edges are available.
extension DataFlowSemaPhase {
    func validateTypeParameterUpperBounds(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine,
        precompiledFiles: Set<FileID> = []
    ) {
        for pending in symbols.typeParametersPendingDeclaredBoundCheck() {
            if let site = pending.declSite, precompiledFiles.contains(site.start.file) { continue }
            guard let typeParamInfo = symbols.symbol(pending.symbol) else {
                continue
            }
            if let declaredBounds = pending.declaredBounds {
                Self.checkRepeatedNominalUpperBounds(
                    typeParamName: typeParamInfo.name, bounds: declaredBounds,
                    declSite: pending.declSite, symbols: symbols, types: types,
                    interner: interner, diagnostics: diagnostics
                )
            }
            Self.checkConflictingClassUpperBounds(
                typeParamName: typeParamInfo.name,
                bounds: symbols.typeParameterUpperBounds(for: pending.symbol),
                declSite: pending.declSite,
                symbols: symbols,
                types: types,
                interner: interner,
                diagnostics: diagnostics
            )
        }

        let argumentBoundsValidator = TypeArgumentBoundsValidator(symbols: symbols, types: types, diagnostics: diagnostics)
        for pending in symbols.typeArgumentBoundChecksPendingValidation() {
            // Imported declaration stubs may erase inaccessible or raw parents.
            // The classfile already validated its declaration; source uses are checked.
            if let range = pending.range, precompiledFiles.contains(range.start.file) { continue }
            argumentBoundsValidator.validate(
                symbol: pending.symbol,
                arguments: pending.arguments,
                range: pending.range,
                allowsTypeParameterArguments: pending.allowsTypeParameterArguments
            )
        }
    }

    /// Kotlin rejects a second bound of the same nominal classifier even
    /// when type arguments or use-site nullability differ. Do not confuse
    /// another type parameter or a structural function/captured type with
    /// a nominal classifier; those require different diagnostic policies.
    static func checkRepeatedNominalUpperBounds(
        typeParamName: InternedString,
        bounds: [TypeID],
        declSite: SourceRange?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine
    ) {
        enum Classifier: Hashable {
            case nominal(SymbolID)
            case builtin(TypeID)
        }
        var seen: Set<Classifier> = []
        var reported: Set<Classifier> = []
        for bound in bounds {
            let classifier: Classifier
            switch types.kind(of: bound) {
            case let .classType(classType):
                classifier = .nominal(classType.classSymbol)
            case .primitive, .stringStruct, .any, .nothing, .unit, .nullableUnit, .platformUnit:
                classifier = .builtin(types.makeNonNullable(bound))
            default:
                continue
            }
            if !seen.insert(classifier).inserted, reported.insert(classifier).inserted {
                let parameterName = interner.resolve(typeParamName)
                let boundName = types.displayName(of: bound, symbols: symbols, interner: interner)
                diagnostics.error(
                    "KSWIFTK-SEMA-REPEATED-BOUND",
                    "Type parameter '\(parameterName)' already has this bound: '\(boundName)'.",
                    range: declSite
                )
            }
        }
    }

    static func checkConflictingClassUpperBounds(
        typeParamName: InternedString,
        bounds: [TypeID],
        declSite: SourceRange?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine
    ) {
        guard let conflict = LeanParser.firstConflictingClassUpperBounds(
            count: bounds.count,
            diagnostics: diagnostics,
            at: declSite,
            kindAt: { index in
                switch types.kind(of: bounds[index]) {
                case .primitive:
                    .primitive
                case .stringStruct:
                    .stringStruct
                case let .classType(classType):
                    symbols.symbol(classType.classSymbol)?.kind == .interface ? .interfaceType : .classType
                default:
                    .other
                }
            },
            isSubtype: { left, right in
                types.isSubtype(bounds[left], bounds[right])
            }
        ) else {
            return
        }
        let lhsName = types.displayName(of: bounds[conflict.left], symbols: symbols, interner: interner)
        let rhsName = types.displayName(of: bounds[conflict.right], symbols: symbols, interner: interner)
        diagnostics.error(
            "KSWIFTK-SEMA-0305",
            "Type parameter '\(interner.resolve(typeParamName))' has conflicting upper bounds: " +
                "'\(lhsName)' and '\(rhsName)' cannot both be satisfied by any single type.",
            range: declSite
        )
    }
}

extension DataFlowSemaPhase {
    private static var bundledUuidSourcePath: String {
        "__bundled_kotlin/uuid/Uuid.kt"
    }

    func reusableSyntheticUuidSourceCompanionSymbol(
        fqName: [InternedString],
        sourceFileID: FileID,
        ownerSymbol: SymbolID,
        ctx: CompilationContext,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID? {
        guard isBundledUuidSource(sourceFileID, ctx: ctx),
              matchesFQName(fqName, ["kotlin", "uuid", "Uuid", "Companion"], interner: interner),
              let companionSymbol = symbols.companionObjectSymbol(for: ownerSymbol),
              let companion = symbols.symbol(companionSymbol),
              companion.kind == .object,
              companion.flags.contains(.synthetic),
              companion.fqName == fqName
        else {
            return nil
        }
        return companionSymbol
    }

    private func matchesFQName(
        _ fqName: [InternedString],
        _ components: [String],
        interner: StringInterner
    ) -> Bool {
        fqName == components.map { interner.intern($0) }
    }

    private func isBundledUuidSource(_ sourceFileID: FileID, ctx: CompilationContext) -> Bool {
        ctx.sourceManager.path(of: sourceFileID) == Self.bundledUuidSourcePath
    }
}

extension DataFlowSemaPhase {
    func makeImportedLibraryIndexRecord(
        _ record: CompactMetadataIndexRecord,
        path: String,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        nominalTypeParametersSignature: (String) -> String?
    ) -> ImportedLibrarySymbolRecord? {
        if record.kind == .function || record.kind == .constructor {
            guard (0 ... ImportedLibraryLimits.maxCallableArity).contains(record.arity) else {
                diagnostics.error(
                    "KSWIFTK-LIB-0024",
                    "Callable arity \(record.arity) in '\(path)' is outside the supported range 0...\(ImportedLibraryLimits.maxCallableArity)",
                    range: nil
                )
                return nil
            }
        }
        func fqName(_ value: String) -> [InternedString] {
            interner.internQualifiedName(value)
        }
        func optionalFQName(_ value: String?) -> [InternedString]? {
            guard let value else { return nil }
            let result = fqName(value)
            return result.isEmpty ? nil : result
        }
        let name = fqName(record.fqName)
        guard !name.isEmpty else { return nil }
        let ownerSignature = record.fqName.lastIndex(of: ".").flatMap {
            nominalTypeParametersSignature(String(record.fqName[..<$0]))
        }
        // The compact index contains only fixed-width shell fields. Callable
        // body evidence lives in the record line, read on signature loading.
        return ImportedLibrarySymbolRecord(
            kind: record.kind,
            visibility: record.visibility,
            constructorVisibilityInherited: record.constructorVisibilityInherited,
            mangledName: record.mangledName,
            fqName: name,
            arity: record.arity,
            isSuspend: record.isSuspend,
            isInline: record.isInline,
            isOperator: record.isOperator,
            isInfix: record.isInfix,
            isOverride: record.isOverride,
            isMemberExtension: record.isMemberExtension,
            receiverOwnerFQName: optionalFQName(record.receiverOwnerFQName),
            defaultStubExternalLinkName: record.defaultStubExternalLinkName,
            externalLinkName: record.externalLinkName,
            companionObjectFQName: optionalFQName(record.companionObjectFQName),
            objectInitializerLinkName: record.objectInitializerLinkName,
            companionInitializerLinkName: record.companionInitializerLinkName,
            enumStaticInitLinkName: record.enumStaticInitLinkName,
            isDataClass: record.isDataClass,
            isOpenClass: record.isOpenClass,
            isInnerClass: record.isInnerClass,
            modality: record.modality,
            isSealedClass: record.isSealedClass,
            isFunInterface: record.isFunInterface,
            isValueClass: record.isValueClass,
            isExpect: record.isExpect,
            isActual: record.isActual,
            propertyReceiverTypeSignature: record.propertyReceiverTypeSignature,
            propertyGetterExternalLinkName: record.propertyGetterExternalLinkName,
            propertySetterVisibility: record.propertySetterVisibility,
            isMutable: record.isMutable,
            nominalTypeParametersSignature: record.nominalTypeParametersSignature,
            ownerNominalTypeParametersSignature: ownerSignature
        )
    }
}

struct UnresolvedHeader: @unchecked Sendable {
    let declarationID: DeclID
    let declaration: Decl
}

struct PreparedFileHeaders: Sendable {
    let aliases: [UnresolvedHeader]
    let remaining: [UnresolvedHeader]

    init(file: ASTFile, arena: ASTArena) {
        var aliases: [UnresolvedHeader] = []
        var remaining: [UnresolvedHeader] = []
        for declarationID in file.topLevelDecls {
            guard let declaration = arena.decl(declarationID) else { continue }
            let header = UnresolvedHeader(declarationID: declarationID, declaration: declaration)
            if case .typeAliasDecl = declaration {
                aliases.append(header)
            } else {
                remaining.append(header)
            }
        }
        self.aliases = aliases
        self.remaining = remaining
    }
}

private final class HeaderPreparationWork: @unchecked Sendable {
    let files: [ASTFile]
    let arena: ASTArena

    init(files: [ASTFile], arena: ASTArena) {
        self.files = files
        self.arena = arena
    }

    func prepare(_ index: Int) -> PreparedFileHeaders {
        PreparedFileHeaders(file: files[index], arena: arena)
    }
}

extension DataFlowSemaPhase {
    func prepareFileHeaders(files: [ASTFile], arena: ASTArena, jobs: Int) -> [PreparedFileHeaders] {
        guard jobs > 1, files.count > 1 else {
            return files.map { PreparedFileHeaders(file: $0, arena: arena) }
        }
        let work = HeaderPreparationWork(files: files, arena: arena)
        // The task cannot throw. LargeStackExecutor propagates only task errors.
        return try! SemaPerFileExecutor.collect(count: files.count, jobs: jobs) { index in
            work.prepare(index)
        }
    }
}

func registerSyntheticAnnotationClass(
    named name: String,
    packageFQName: [InternedString],
    packageSymbol: SymbolID,
    symbols: SymbolTable,
    interner: StringInterner
) {
    let className = interner.intern(name)
    let classFQName = packageFQName + [className]
    let classSymbol: SymbolID
    if let existing = symbols.lookup(fqName: classFQName) {
        classSymbol = existing
    } else {
        classSymbol = symbols.define(
            kind: .annotationClass,
            name: className,
            fqName: classFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
    }
    if packageSymbol != .invalid {
        symbols.setParentSymbol(packageSymbol, for: classSymbol)
    }
}

/// One-line rows for member stubs that share an owner, symbol table and
/// interner. Each row forwards to its family's own registration wrapper, so
/// that wrapper's dedup and overwrite rules apply unchanged; rows run in
/// source order, which keeps SymbolID assignment identical.
struct SyntheticMemberRows {
    let register: (_ name: String, _ externalLinkName: String, _ parameters: [(name: String, type: TypeID)], _ returnType: TypeID) -> Void

    func fn(_ name: String, _ externalLinkName: String, _ parameters: [(name: String, type: TypeID)] = [], ret returnType: TypeID) {
        register(name, externalLinkName, parameters, returnType)
    }
}

func ensureSyntheticObjectSymbol(
    named name: String,
    in pkg: [InternedString],
    symbols: SymbolTable,
    interner: StringInterner
) -> SymbolID {
    let internedName = interner.intern(name)
    let fqName = pkg + [internedName]
    if let existing = symbols.lookup(fqName: fqName) {
        return existing
    }
    return symbols.define(
        kind: .object,
        name: internedName,
        fqName: fqName,
        declSite: nil,
        visibility: .public,
        flags: [.synthetic]
    )
}

func ensureSyntheticPackageHierarchy(
    fqName path: [InternedString],
    symbols: SymbolTable
) -> [InternedString] {
    guard !path.isEmpty else { return path }
    var fqName: [InternedString] = []
    for part in path {
        fqName.append(part)
        if symbols.lookup(fqName: fqName) == nil {
            _ = symbols.define(
                kind: .package,
                name: part,
                fqName: fqName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
    }
    return fqName
}

struct SyntheticStubSkipStats {
    var skippedCount = 0
    private var skippedSamples: [(owner: String, name: String, arity: Int)] = []

    mutating func recordSkip(
        ownerFQName: [InternedString],
        name: InternedString,
        arity: Int,
        interner: StringInterner
    ) {
        skippedCount += 1
        guard skippedSamples.count < 20 else { return }
        let owner = ownerFQName.map { interner.resolve($0) }.joined(separator: ".")
        skippedSamples.append((owner: owner, name: interner.resolve(name), arity: arity))
    }

    func logIfEnabled() {
        guard ProcessInfo.processInfo.environment["KSWIFTK_DEBUG_STDLIB_STUB_SKIP"] == "1",
              skippedCount > 0
        else {
            return
        }
        FileHandle.standardError.write(
            Data("skipped \(skippedCount) synthetic stub(s) due to bundled Kotlin source\n".utf8)
        )
        for sample in skippedSamples {
            FileHandle.standardError.write(
                Data("  skip: \(sample.owner).\(sample.name)(arity=\(sample.arity))\n".utf8)
            )
        }
        if skippedCount > skippedSamples.count {
            FileHandle.standardError.write(
                Data("  ... and \(skippedCount - skippedSamples.count) more\n".utf8)
            )
        }
    }
}

final class SyntheticStubSkipStatsCollector {
    // The environment switch is a process-start diagnostic opt-in. Avoid
    // counters and sample-name rendering on the normal registration path.
    private var stats: SyntheticStubSkipStats? =
        ProcessInfo.processInfo.environment["KSWIFTK_DEBUG_STDLIB_STUB_SKIP"] == "1"
        ? SyntheticStubSkipStats() : nil

    func recordSkip(
        ownerFQName: [InternedString],
        name: InternedString,
        arity: Int,
        interner: StringInterner
    ) {
        stats?.recordSkip(
            ownerFQName: ownerFQName,
            name: name,
            arity: arity,
            interner: interner
        )
    }

    func logIfEnabled() {
        stats?.logIfEnabled()
    }
}

func shouldSkipSyntheticStub(
    bundledIndex: BundledDeclarationIndex,
    ownerFQName: [InternedString],
    name: InternedString,
    arity: Int
) -> Bool {
    bundledIndex.contains(ownerFQName: ownerFQName, name: name, arity: arity)
}

func nominalType(_ symbol: SymbolID, types: TypeSystem) -> TypeID {
    types.make(.classType(ClassType(
        classSymbol: symbol,
        args: [],
        nullability: .nonNull
    )))
}

extension DataFlowSemaPhase {
    func unsafeVarianceTypeParameterSymbols(
        in typeRefID: TypeRefID?,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        sourceManager: SourceManager?,
        localTypeParameters: [InternedString: SymbolID],
        relativeOwnerFQName: [InternedString]?,
        currentPackageFQName: [InternedString]?,
        imports: [ImportDecl],
        diagnostics: DiagnosticEngine?,
        usageRange: SourceRange?
    ) -> Set<SymbolID> {
        guard let typeRefID else { return [] }
        return LeanParser.unsafeVarianceSymbols(
            in: typeRefID,
            arena: ast.arena,
            types: types,
            localSymbols: Set(localTypeParameters.values)
        ) { base in
            self.resolveTypeRef(
                base,
                ast: ast,
                symbols: symbols,
                types: types,
                interner: interner,
                sourceManager: sourceManager,
                localTypeParameters: localTypeParameters,
                relativeOwnerFQName: relativeOwnerFQName,
                currentPackageFQName: currentPackageFQName,
                imports: imports,
                diagnostics: diagnostics,
                usageRange: usageRange
            )
        }
    }
}
