import Foundation

extension LeanBundledPredeclareRowInput {
    private static let arrayNominals = [
        "Array", "BooleanArray", "ByteArray", "CharArray", "DoubleArray", "FloatArray", "IntArray",
        "LongArray", "ShortArray", "UByteArray", "UShortArray", "UIntArray", "ULongArray",
    ]

    /// Order is the former `predeclareBundled*` call order and is load-bearing.
    /// Each row sweeps `ast.sortedFiles` in order. Reordering rows or folding them
    /// into one sweep shifts SymbolID assignments and later Sema golden IDs.
    static let early: [LeanBundledPredeclareRowInput] = [
        // KSP-706: list/map/sequence `zip`/`partition`/`unzip` stubs build `Pair<...>`
        // return types before `collectAllHeaders` reaches `Tuples.kt`.
        .init(packageFQName: ["kotlin"], kind: .classOnly, names: ["Pair", "Triple"], shells: ["Pair", "Triple"]),
        .init(
            packageFQName: ["kotlin", "collections"], kind: .classOrInterface,
            ownerNominals: ["HashSet", "LinkedHashSet", "MutableSet", "Set"],
            bundledStdlibOnly: true
        ),
        .init(
            packageFQName: ["kotlin", "collections"], kind: .classOrInterface,
            ownerNominals: ["Map", "MutableMap"],
            bundledStdlibOnly: true
        ),
        .init(
            packageFQName: ["kotlin"], kind: .interfaceOnly, names: ["Comparator"],
            authoredNominals: [.init(packageFQName: ["kotlin"], kind: .interface, names: ["Comparator"])],
            bundledStdlibOnly: true,
            skipFileIfDefined: ["kotlin", "Comparator"]
        ),
        // Keep existing synthetic free overloads on the real interface.
        .init(
            packageFQName: ["kotlinx", "cinterop"], kind: .interfaceOnly,
            names: ["NativeFreeablePlacement"], bundledStdlibOnly: true
        ),
        .init(
            packageFQName: ["kotlin"],
            authoredNominals: [.init(packageFQName: ["kotlin"], kind: .class, names: arrayNominals)],
            bundledStdlibOnly: true, skipFileIfDefined: ["kotlin", "Array"], shells: arrayNominals,
            firstShellTypeParameter: "T"
        ),
        .init(
            packageFQName: ["java", "io"], kind: .classOnly, names: ["ByteArrayInputStream"],
            bundledStdlibOnly: true, skipSweepIfDefined: ["java", "io", "ByteArrayInputStream"]
        ),
        .init(
            packageFQName: ["java", "io"], kind: .classOnly, names: ["ByteArrayOutputStream"],
            bundledStdlibOnly: true, skipSweepIfDefined: ["java", "io", "ByteArrayOutputStream"]
        ),
        .init(
            authoredNominals: [
                .init(packageFQName: ["java", "nio", "charset"], kind: .class, names: ["Charset"]),
                .init(packageFQName: ["kotlin", "text"], kind: .typeAlias, names: ["Charset"]),
                .init(packageFQName: ["kotlin", "text"], kind: .object, names: ["Charsets"]),
            ],
            skipSweepIfDefined: ["java", "nio", "charset", "Charset"]
        ),
        .init(
            authoredNominals: [.init(packageFQName: ["java", "util"], kind: .class, names: ["Locale"])],
            skipSweepIfDefined: ["java", "util", "Locale"]
        ),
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
            authoredNominals: [.init(packageFQName: ["kotlin", "time"], kind: .class, names: ["ExperimentalTime"])],
            bundledStdlibOnly: true
        ),
        // Native concurrency registers bridge signatures against this opaque
        // handle; let the bundled declaration claim its existing nominal.
        .init(packageFQName: ["kotlin", "native", "internal"], kind: .classOnly,
              names: ["NativePtr"], bundledStdlibOnly: true),
        .init(packageFQName: ["kotlin", "reflect"], names: ["KVariance"]),
        .init(packageFQName: ["kotlin", "reflect"], names: ["KTypeProjection"]),
        // Claim the source-backed reflection interfaces before synthetic member bootstrap.
        .init(
            packageFQName: ["kotlin", "reflect"],
            names: [
                "KAnnotatedElement", "KClassifier", "KDeclarationContainer", "KFunction",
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
        .init(
            authoredNominals: [.init(packageFQName: ["kotlinx", "coroutines", "test"], kind: .interface, names: ["TestScope"])]
        ),
        .init(
            authoredNominals: [.init(packageFQName: ["kotlinx", "coroutines", "test"], kind: .class, names: ["TestCoroutineScheduler"])]
        ),
        // The Native stdlib supplies File's nominal ABI-facing members.
        // Claim it before the Java I/O bootstrap registers fallback members.
        .init(
            packageFQName: ["java", "io"], kind: .classOnly, names: ["File"],
            bundledStdlibOnly: true, skipSweepIfDefined: ["java", "io", "File"]
        ),
        // Early collection and I/O signatures refer to the actual Sequence
        // interface; its source header owns the generic binder and iterator.
        .init(
            packageFQName: ["kotlin", "sequences"], kind: .interfaceOnly, names: ["Sequence"],
            authoredNominals: [.init(packageFQName: ["kotlin", "sequences"], kind: .interface, names: ["Sequence"])]
        ),
        // The actual Flow interface (including a vendored source declaration)
        // must own its header before the coroutine bootstrap supplies an absent
        // nominal and legacy collect member. No source-origin privileges change.
        .init(
            packageFQName: ["kotlinx", "coroutines", "flow"], kind: .interfaceOnly,
            names: ["Flow"]
        ),
        // The Channel bootstrap must see the ordinary compatibility alias
        // before installing the declaration-free residual alias.
        .init(
            authoredNominals: [.init(packageFQName: ["kotlinx", "coroutines", "channels"], kind: .typeAlias, names: ["ReceiveChannel"])],
            bundledStdlibOnly: true
        ),
    ]
}

private func leanBundledPredeclareInput(
    rows: [LeanBundledPredeclareRowInput],
    ast: ASTModule,
    fileScopes: [Int32: FileScope],
    sourceManager: SourceManager,
    interner: StringInterner
) -> (rows: [LeanBundledPredeclareRowInput], files: [LeanBundledPredeclareFileInput]) {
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
        let hasAuthoredAuthority = sourceManager.hasBundledDeclarationAuthority(for: file.fileID)
        let origin = sourceManager.origin(of: file.fileID)
        return LeanBundledPredeclareFileInput(
            packageFQName: file.packageFQName.map { interner.resolve($0) },
            // The legacy planner's filename selectors are only meaningful
            // for authored bundled declarations. No path is authorized for
            // users or imported/plugin projections. Keep the wider bundled
            // flag for rows that select ordinary nominal names.
            isBundledStdlib: origin?.isBundledStdlib == true,
            isBundledSource: origin == .bundledStdlib && hasAuthoredAuthority,
            hasFileScope: fileScopes[file.fileID.rawValue] != nil,
            decls: decls
        )
    }
    return (rows, inputFiles)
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
            rows: LeanBundledPredeclareRowInput.early,
            ast: ast,
            fileScopes: fileScopes,
            sourceManager: sourceManager,
            interner: interner
        )
        let plan = requireLeanResult(LeanParser.bundledPredeclarePlan(rows: input.rows, files: input.files))
        // Lean supplies the static row/file schedule. Symbol lookups stay at their original
        // execution points because they can materialize lazy imports and allocate SymbolIDs.
        for (row, rowPlan) in zip(input.rows, plan) {
            let packageFQName = intern(row.packageFQName)
            _ = intern(row.names)
            let skipFileFQName = intern(row.skipFileIfDefined)
            let skipSweepFQName = row.skipSweepIfDefined.isEmpty ? [] : intern(row.skipSweepIfDefined)
            // The class-only rows must be skipped only for actual classes.
            // An imported callable with the same FQName does not own a
            // ClassLoader/stream/File declaration or its early signatures.
            let ownedBeforeSweep: Bool
            if !rowPlan.hasSkipSweepQuery {
                ownedBeforeSweep = false
            } else if row.kind == .classOnly {
                ownedBeforeSweep = symbols.lookupAll(fqName: skipSweepFQName).contains {
                    symbols.symbol($0)?.kind == .class
                }
            } else {
                ownedBeforeSweep = symbols.lookup(fqName: skipSweepFQName) != nil
            }
            let fileActions = Dictionary(uniqueKeysWithValues: rowPlan.fileActions.map { ($0.fileIndex, $0) })
            if !ownedBeforeSweep {
                for fileIndex in ast.sortedFiles.indices {
                    let file = ast.sortedFiles[fileIndex]
                    guard let action = fileActions[fileIndex] else { continue }
                    guard let fileScope = fileScopes[file.fileID.rawValue] else { continue }
                    if action.ownerKind == .nominal {
                        // Actual nominal declarations were already interned by
                        // the frontend. Keep owner lookups at each file's sweep
                        // position, and only skip a co-located file if all
                        // selected owners are already materialized.
                        let allOwnersDefined = action.ownerNominalIndices.allSatisfy { index in
                            let name = interner.intern(row.ownerNominals[index])
                            return symbols.lookup(fqName: packageFQName + [name]) != nil
                        }
                        if allOwnersDefined { continue }
                    } else if !skipFileFQName.isEmpty, symbols.lookup(fqName: skipFileFQName) != nil {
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
