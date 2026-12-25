import Foundation

/// One early-predeclare target: source files whose top-level nominals must own
/// their symbols before synthetic stub registration builds signatures that
/// name them (the normal `collectAllHeaders` pass reaches them too late).
///
/// Rows run in `early` order and each row sweeps `ast.sortedFiles` in order, so
/// the table fixes SymbolID assignment order. Reordering rows, or folding two
/// rows into one sweep, shifts every later `$N` in the Sema goldens.
struct BundledPredeclareRow {
    /// Which declaration kinds count as the target. Set/Map use
    /// `.classOrInterface`: `.any` would define the typealiases of
    /// `CollectionAliases.kt` ahead of their turn.
    enum DeclKind { case classOnly, interfaceOnly, classOrInterface, any }

    var packageFQName: [String] = []
    var kind: DeclKind = .any
    var names: [String] = []
    var paths: [String] = []
    var basenameNominals: [String: String] = [:]
    var bundledStdlibOnly = false
    var skipFileIfDefined: [String] = []
    /// Skips the whole sweep when this FQ name is already owned. Looked up once,
    /// before the sweep. `SymbolTable.lookup` drains lazily imported entries and
    /// so allocates SymbolIDs: which of the two lookups a row uses, and when, is
    /// observable and must match the former per-nominal functions.
    var skipSweepIfDefined: [String] = []
    var shells: [String] = []
    var firstShellTypeParameter: String?

}

extension BundledPredeclareRow {
    /// Order is the former `predeclareBundled*` call order and is load-bearing.
    static let early: [BundledPredeclareRow] = [
        // KSP-706: list/map/sequence `zip`/`partition`/`unzip` stubs build `Pair<...>`
        // return types before `collectAllHeaders` reaches `Tuples.kt`.
        .init(packageFQName: ["kotlin"], kind: .classOnly, names: ["Pair", "Triple"], shells: ["Pair", "Triple"]),
        .init(
            packageFQName: ["kotlin", "collections"], kind: .classOrInterface,
            basenameNominals: [
                "Set.kt": "Set", "MutableSet.kt": "MutableSet",
                "HashSet.kt": "HashSet", "LinkedHashSet.kt": "LinkedHashSet",
            ],
            bundledStdlibOnly: true
        ),
        .init(
            packageFQName: ["kotlin", "collections"], kind: .classOrInterface,
            basenameNominals: ["Map.kt": "Map", "MutableMap.kt": "MutableMap"],
            bundledStdlibOnly: true
        ),
        .init(
            packageFQName: ["kotlin"], kind: .interfaceOnly, names: ["Comparator"],
            paths: ["__bundled_kotlin/Comparator.kt"], bundledStdlibOnly: true,
            skipFileIfDefined: ["kotlin", "Comparator"]
        ),
        // Keep existing synthetic free overloads on the real interface.
        .init(
            packageFQName: ["kotlinx", "cinterop"], kind: .interfaceOnly,
            names: ["NativeFreeablePlacement"], bundledStdlibOnly: true
        ),
        .init(
            packageFQName: ["kotlin"], paths: ["__bundled_kotlin/ArrayIntrinsics.kt"],
            bundledStdlibOnly: true, skipFileIfDefined: ["kotlin", "Array"],
            shells: [
                "Array", "BooleanArray", "ByteArray", "CharArray", "DoubleArray", "FloatArray", "IntArray",
                "LongArray", "ShortArray", "UByteArray", "UShortArray", "UIntArray", "ULongArray",
            ],
            firstShellTypeParameter: "T"
        ),
        .init(
            packageFQName: ["java", "io"], kind: .classOnly, names: ["ByteArrayOutputStream"],
            bundledStdlibOnly: true, skipSweepIfDefined: ["java", "io", "ByteArrayOutputStream"]
        ),
        .init(
            paths: ["__bundled_java/nio/charset/Charset.kt", "__bundled_kotlin/text/StringEncoding.kt"],
            skipSweepIfDefined: ["java", "nio", "charset", "Charset"]
        ),
        .init(paths: ["__bundled_java/util/Locale.kt"], skipSweepIfDefined: ["java", "util", "Locale"]),
        .init(
            packageFQName: ["java", "io"], kind: .classOnly, names: ["SequenceInputStream"],
            bundledStdlibOnly: true, skipSweepIfDefined: ["java", "io", "SequenceInputStream"]
        ),
        .init(packageFQName: ["kotlin", "random"], names: ["Random"]),
        .init(packageFQName: ["java", "util"], names: ["Random"]),
        .init(
            packageFQName: ["java", "lang"], kind: .classOnly, names: ["ClassLoader"],
            bundledStdlibOnly: true, skipSweepIfDefined: ["java", "lang", "ClassLoader"]
        ),
        .init(packageFQName: ["kotlin", "native"], names: ["OsFamily"]),
        // The native allocation intrinsics attach their signatures to this
        // interface before ordinary bundled headers are collected.
        .init(packageFQName: ["kotlinx", "cinterop"], kind: .interfaceOnly,
              names: ["NativePlacement"], bundledStdlibOnly: true),
        // Pinned's existing native bridge signatures must refer to the source
        // nominal when available, not to a competing synthetic class.
        .init(packageFQName: ["kotlinx", "cinterop"], kind: .classOnly,
              names: ["Pinned"], bundledStdlibOnly: true),
        .init(packageFQName: ["kotlin", "native", "runtime"], names: ["MemoryUsage"]),
        .init(packageFQName: ["kotlin", "native"], names: ["CpuArchitecture"]),
        .init(
            packageFQName: ["kotlin", "annotation"],
            names: ["AnnotationRetention", "AnnotationTarget", "MustBeDocumented", "Repeatable", "Retention", "Target"]
        ),
        // KSP-1472: claim the real annotation first so the opt-in bootstrap augments it
        // instead of creating a second class with the same FQName.
        .init(
            packageFQName: ["kotlin", "time"], names: ["ExperimentalTime"],
            paths: ["__bundled_kotlin/time/ExperimentalTime.kt"], bundledStdlibOnly: true
        ),
        // Native concurrency registers bridge signatures against this opaque
        // handle; let the bundled declaration claim its existing nominal.
        .init(packageFQName: ["kotlin", "native", "internal"], kind: .classOnly,
              names: ["NativePtr"], bundledStdlibOnly: true),
        .init(packageFQName: ["kotlin", "reflect"], names: ["KVariance"]),
        .init(packageFQName: ["kotlin", "reflect"], names: ["KTypeProjection"]),
        // KSP-1323: annotation classes cannot claim synthetic shells, so AssociatedObjectKey must be
        // predeclared; the marker interfaces take the same path for a single owner.
        .init(
            packageFQName: ["kotlin", "reflect"],
            names: [
                "AssociatedObjectKey", "KAnnotatedElement", "KClassifier", "KDeclarationContainer", "KFunction",
                "KMutableProperty", "KParameter", "KProperty", "KTypeParameter",
            ]
        ),
        .init(
            packageFQName: ["kotlin", "coroutines", "cancellation"], kind: .classOnly,
            names: ["CancellationException"]
        ),
        .init(
            packageFQName: ["kotlinx", "cinterop"], kind: .interfaceOnly,
            names: ["CEnum"], bundledStdlibOnly: true
        ),
        .init(packageFQName: ["kotlin", "native", "runtime"], names: ["GCInfo"]),
        .init(packageFQName: ["kotlin", "native", "runtime"], names: ["RootSetStatistics"]),
        // The Native stdlib supplies File's nominal ABI-facing members.
        // Claim it before the Java I/O bootstrap registers fallback members.
        .init(
            packageFQName: ["java", "io"], kind: .classOnly, names: ["File"],
            bundledStdlibOnly: true, skipSweepIfDefined: ["java", "io", "File"]
        ),
    ]
}

private func leanBundledPredeclareRowKind(_ kind: BundledPredeclareRow.DeclKind) -> LeanBundledPredeclareRowKind {
    switch kind {
    case .classOnly: .classOnly
    case .interfaceOnly: .interfaceOnly
    case .classOrInterface: .classOrInterface
    case .any: .any
    }
}

private func leanBundledPredeclareInput(
    rows: [BundledPredeclareRow],
    ast: ASTModule,
    fileScopes: [Int32: FileScope],
    sourceManager: SourceManager,
    interner: StringInterner
) -> (rows: [LeanBundledPredeclareRowInput], files: [LeanBundledPredeclareFileInput]) {
    let inputRows = rows.map { row in
        LeanBundledPredeclareRowInput(
            packageFQName: row.packageFQName,
            kind: leanBundledPredeclareRowKind(row.kind),
            names: row.names,
            paths: row.paths,
            basenameNominals: row.basenameNominals
                .map { LeanBundledPredeclareBasenameNominal(basename: $0.key, nominal: $0.value) }
                .sorted { $0.basename < $1.basename },
            bundledStdlibOnly: row.bundledStdlibOnly,
            skipFileIfDefined: row.skipFileIfDefined,
            skipSweepIfDefined: row.skipSweepIfDefined,
            shells: row.shells,
            firstShellTypeParameter: row.firstShellTypeParameter
        )
    }
    let inputFiles = ast.sortedFiles.map { file in
        var decls: [LeanBundledPredeclareDeclInput] = []
        for declID in file.topLevelDecls {
            guard let decl = ast.arena.decl(declID) else { continue }
            switch decl {
            case let .classDecl(declaration):
                decls.append(LeanBundledPredeclareDeclInput(kind: .class, name: interner.resolve(declaration.name)))
            case let .interfaceDecl(declaration):
                decls.append(LeanBundledPredeclareDeclInput(kind: .interface, name: interner.resolve(declaration.name)))
            case let .objectDecl(declaration):
                decls.append(LeanBundledPredeclareDeclInput(kind: .object, name: interner.resolve(declaration.name)))
            case let .typeAliasDecl(declaration):
                decls.append(LeanBundledPredeclareDeclInput(kind: .typeAlias, name: interner.resolve(declaration.name)))
            case .funDecl, .propertyDecl, .enumEntryDecl:
                break
            }
        }
        return LeanBundledPredeclareFileInput(
            packageFQName: file.packageFQName.map { interner.resolve($0) },
            path: sourceManager.path(of: file.fileID),
            isBundledStdlib: sourceManager.origin(of: file.fileID)?.isBundledStdlib == true,
            hasFileScope: fileScopes[file.fileID.rawValue] != nil,
            decls: decls
        )
    }
    return (inputRows, inputFiles)
}

extension DataFlowSemaPhase {
    func predeclareNominalTypeHeaders(
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        scope: Scope,
        sourceManager: SourceManager,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        into predeclared: inout [DeclID: SymbolID]
    ) {
        for declID in file.topLevelDecls {
            guard predeclared[declID] == nil else { continue }
            guard let decl = ast.arena.decl(declID) else { continue }
            switch decl {
            case .classDecl, .interfaceDecl, .objectDecl, .typeAliasDecl:
                break
            case .funDecl, .propertyDecl, .enumEntryDecl:
                continue
            }
            guard let declaration = topLevelDeclarationDescriptor(for: decl) else {
                continue
            }
            predeclared[declID] = defineTopLevelSymbol(
                declaration: declaration,
                decl: decl,
                file: file,
                symbols: symbols,
                scope: scope,
                sourceManager: sourceManager,
                diagnostics: diagnostics,
                interner: interner
            )
        }
    }

    func predeclareBundledEarlyHeaders(
        ast: ASTModule,
        fileScopes: [Int32: FileScope],
        symbols: SymbolTable,
        types: TypeSystem,
        sourceManager: SourceManager,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        into predeclared: inout [DeclID: SymbolID]
    ) {
        func intern(_ names: [String]) -> [InternedString] {
            names.map { interner.intern($0) }
        }

        let input = leanBundledPredeclareInput(
            rows: BundledPredeclareRow.early,
            ast: ast,
            fileScopes: fileScopes,
            sourceManager: sourceManager,
            interner: interner
        )
        let plan = requireLeanResult(LeanParser.bundledPredeclarePlan(rows: input.rows, files: input.files))
        // Lean supplies the static row/file schedule. Symbol lookups stay at their original
        // execution points because they can materialize lazy imports and allocate SymbolIDs.
        for (row, rowPlan) in zip(input.rows, plan.rows) {
            let packageFQName = intern(row.packageFQName)
            _ = intern(row.names)
            let skipFileFQName = intern(row.skipFileIfDefined)
            let skipSweepFQName = row.skipSweepIfDefined.isEmpty ? [] : intern(row.skipSweepIfDefined)
            let ownedBeforeSweep = rowPlan.hasSkipSweepQuery && symbols.lookup(fqName: skipSweepFQName) != nil
            let fileActions = Dictionary(uniqueKeysWithValues: rowPlan.fileActions.map { ($0.fileIndex, $0) })
            let basenameInternActions = Dictionary(uniqueKeysWithValues: rowPlan.basenameNominalInternActions.map {
                ($0.fileIndex, $0.basenameNominalIndex)
            })
            if !ownedBeforeSweep {
                var internedBasenameNominals: [Int: InternedString] = [:]
                for fileIndex in ast.sortedFiles.indices {
                    let file = ast.sortedFiles[fileIndex]
                    if let basenameNominalIndex = basenameInternActions[fileIndex] {
                        internedBasenameNominals[basenameNominalIndex] = interner.intern(
                            row.basenameNominals[basenameNominalIndex].nominal
                        )
                    }
                    guard let action = fileActions[fileIndex] else { continue }
                    guard let fileScope = fileScopes[file.fileID.rawValue] else { continue }
                    var ownerFQName = skipFileFQName
                    if action.ownerKind == .basenameNominal, let basenameNominalIndex = action.basenameNominalIndex,
                       let nominalName = internedBasenameNominals[basenameNominalIndex] {
                        ownerFQName = packageFQName + [nominalName]
                    }
                    if !ownerFQName.isEmpty, symbols.lookup(fqName: ownerFQName) != nil {
                        continue
                    }
                    predeclareNominalTypeHeaders(
                        file: file, ast: ast, symbols: symbols, scope: fileScope,
                        sourceManager: sourceManager, diagnostics: diagnostics,
                        interner: interner, into: &predeclared
                    )
                }
            }
            for shellAction in rowPlan.shellActions {
                let shellName = interner.intern(row.shells[shellAction.shellIndex])
                let fqName = packageFQName + [shellName]
                let shell = symbols.lookup(fqName: fqName) ?? symbols.define(
                    kind: .class, name: shellName, fqName: fqName,
                    declSite: nil, visibility: .public, flags: [.synthetic]
                )
                guard shellAction.hasTypeParameter, let typeParameter = row.firstShellTypeParameter,
                      types.nominalTypeParameterSymbols(for: shell).isEmpty
                else { continue }
                let parameterName = interner.intern(typeParameter)
                let parameterFQName = fqName + [parameterName]
                let parameterSymbol = symbols.lookup(fqName: parameterFQName) ?? symbols.define(
                    kind: .typeParameter, name: parameterName, fqName: parameterFQName,
                    declSite: nil, visibility: .private, flags: []
                )
                types.setNominalTypeParameterSymbols([parameterSymbol], for: shell)
                types.setNominalTypeParameterVariances([.invariant], for: shell)
            }
        }
    }
}

extension DataFlowSemaPhase {
    /// Array storage is a language builtin even when no stdlib headers were loaded.
    /// Attach its read signature to the bootstrap shells, not to source or imported
    /// owners, so their actual operator declarations retain ordinary ownership.
    func registerArrayReadIntrinsics(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        let kotlin = interner.intern("kotlin")
        let name = interner.intern("get")
        let indexName = interner.intern("index")
        let arrays: [(String, TypeID?)] = [
            ("Array", nil), ("BooleanArray", types.booleanType),
            ("ByteArray", types.byteType), ("CharArray", types.charType),
            ("DoubleArray", types.doubleType), ("FloatArray", types.floatType),
            ("IntArray", types.intType), ("LongArray", types.longType),
            ("ShortArray", types.shortType), ("UByteArray", types.ubyteType),
            ("UShortArray", types.ushortType), ("UIntArray", types.uintType),
            ("ULongArray", types.ulongType),
        ]
        for (arrayName, scalar) in arrays {
            let ownerName = [kotlin, interner.intern(arrayName)]
            let memberName = ownerName + [name]
            guard let owner = symbols.lookup(fqName: ownerName),
                  let symbol = symbols.symbol(owner), symbol.kind == .class,
                  symbol.flags.contains(.synthetic),
                  !symbols.isSourceBackedSymbol(owner),
                  symbols.lookupAll(fqName: memberName).isEmpty
            else { continue }

            let parameters = types.nominalTypeParameterSymbols(for: owner)
            let element: TypeID
            if let scalar { element = scalar }
            else if let parameter = parameters.first {
                element = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            } else { continue }
            let receiver = types.make(.classType(ClassType(
                classSymbol: owner, args: parameters.isEmpty ? [] : [.invariant(element)], nullability: .nonNull
            )))
            let member = symbols.define(
                kind: .function, name: name, fqName: memberName, declSite: nil,
                visibility: .public, flags: [.synthetic, .operatorFunction, .arrayReadIntrinsic]
            )
            symbols.setParentSymbol(owner, for: member)
            let index = symbols.define(
                kind: .valueParameter, name: indexName, fqName: memberName + [indexName],
                declSite: nil, visibility: .private, flags: [.synthetic]
            )
            symbols.setParentSymbol(member, for: index)
            symbols.setPropertyType(types.intType, for: index)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: receiver, parameterTypes: [types.intType], returnType: element,
                    valueParameterSymbols: [index], typeParameterSymbols: parameters,
                    classTypeParameterCount: parameters.count
                ), for: member
            )
        }
    }
}
