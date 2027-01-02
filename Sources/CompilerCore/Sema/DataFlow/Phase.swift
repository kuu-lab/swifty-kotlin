import Foundation
import Dispatch

struct HeaderSupertypeClosureKey: Hashable {
    struct ImportKey: Hashable {
        var path: [InternedString]
        var alias: InternedString?
        var isWildcard: Bool
    }

    var ownerID: SymbolID
    var ownerFQName: [InternedString]
    var packageFQName: [InternedString]
    var imports: [ImportKey]
    var symbolCount: Int
}

final class DataFlowSemaPhase: CompilerPhase {
    static let name = "DataFlowSema"

    private let capturesImportedStdlibSnapshot: Bool

    /// computed. Resolving a written supertype clause can re-enter the same
    /// owner closure through unqualified-name recovery; the in-progress set
    /// turns that cyclic descent into an empty contribution instead of an
    /// exponential re-enumeration.
    var declaredSupertypeClosureMemo: [HeaderSupertypeClosureKey: [TypeID]] = [:]
    var declaredSupertypeClosuresInProgress: Set<HeaderSupertypeClosureKey> = []

    func builtinTypeNames(interner: StringInterner) -> BuiltinTypeNames {
        BuiltinTypeNames(interner: interner)
    }

    init(capturingImportedStdlibSnapshot: Bool = false) {
        capturesImportedStdlibSnapshot = capturingImportedStdlibSnapshot
    }

    func prepareModule(
        ctx: CompilationContext, ast: ASTModule
    ) -> (SemaModule, [Int32: FileScope], [DeclID: SymbolID]) {
        let cachedImportSnapshot = KklibSemaSession.cachedSnapshot(options: ctx.options)
        let symbols = cachedImportSnapshot?.makeSymbols() ?? SymbolTable()
        let types = cachedImportSnapshot?.makeTypes(symbols: symbols) ?? TypeSystem()
        types.symbolTable = symbols
        let bindings = BindingTable()
        if ctx.options.emit.isJVM {
            symbols.jvmFilePackages = Dictionary(uniqueKeysWithValues: ast.files.map { ($0.fileID, $0.packageFQName) })
        }

        // Build the bundled declaration index from AST before synthetic registration,
        // but keep bundled SymbolTable header collection after synthetic type foundations.
        let sourceBundledIndex = withSubPhaseTiming("buildBundledIndex", timer: ctx.phaseTimer) {
            BundledDeclarationIndex.build(
                ast: ast,
                sourceManager: ctx.sourceManager,
                interner: ctx.interner,
                includeUserSources: ctx.options.emit.isJVM && ctx.options.stdlibOnly
            )
        }
        var bundledIndex = sourceBundledIndex
        let sema = SemaModule(
            symbols: symbols, types: types,
            bindings: bindings, diagnostics: ctx.diagnostics,
            interner: ctx.interner,
            nameBasedDestructuringMode: ctx.options.nameBasedDestructuringMode,
            bundledIndex: bundledIndex
        )

        sema.requiresResolvedLibraryCalls = ctx.options.emit.isJVM
        sema.stdlibProfile = ctx.options.stdlibProfile
        sema.implicitSignedToUnsignedIntegerConversionEnabled =
            ctx.options.implicitSignedToUnsignedIntegerConversionEnabled
        let fileScopesBeforeImports = KklibSemaSession.shouldCache(options: ctx.options)
            ? nil
            : buildFileScopes(ast: ast, symbols: symbols, interner: ctx.interner)
        let (importedInlineFunctions, importDeferredWork) = withSubPhaseTiming(
            cachedImportSnapshot == nil ? "loadImports" : "restoreImports",
            timer: ctx.phaseTimer
        ) {
            if let cachedImportSnapshot {
                for diagnostic in cachedImportSnapshot.importDiagnostics {
                    ctx.diagnostics.emit(diagnostic)
                }
                return cachedImportSnapshot.makeDeferredWork(
                    phase: self,
                    symbols: symbols,
                    types: types,
                    diagnostics: ctx.diagnostics,
                    interner: ctx.interner,
                    isWasmTarget: ctx.options.target.isWasm
                )
            }
            return loadImports(ctx: ctx, symbols: symbols, types: types)
        }
        let fileScopes = fileScopesBeforeImports
            ?? buildFileScopes(ast: ast, symbols: symbols, interner: ctx.interner)
        sema.importedInlineFunctions = importedInlineFunctions
        sema.klibModules = importDeferredWork.klibModules
        importDeferredWork.lazyLoaderState?.descriptorSink = { [weak sema] symbol, descriptor in
            sema?.importedInlineFunctions.register(descriptor, for: symbol)
        }
        sema.resolveDemandedImportedInlineBodies =
            importDeferredWork.lazyLoaderState?.resolveDemandedInlineBodies
        if !capturesImportedStdlibSnapshot {
            sema.finishImportedSourceVTableCompatibility = { [weak symbols, weak types, diagnostics = ctx.diagnostics, interner = ctx.interner] in
                guard let symbols, let types else { return }
                self.finishImportedSourceVTableCompatibility(
                    importDeferredWork, symbols: symbols, types: types,
                    diagnostics: diagnostics, interner: interner
                )
            }
        }
        if capturesImportedStdlibSnapshot {
            symbols.materializeAllIndexedLibraryState()
            // The snapshot serialises descriptors only; pending bindings are
            // a runtime index concept that is not persisted. Register every
            // deferred inline body now so consumer compiles can still expand
            // calls to them.
            if let lazyState = importDeferredWork.lazyLoaderState {
                registerAllImportedInlineFunctionDescriptors(
                    state: lazyState,
                    symbols: symbols,
                    types: types,
                    diagnostics: ctx.diagnostics,
                    interner: ctx.interner
                )
            }
        }

        // When compiling against bundled stdlib source rather than a prebuilt
        // library artifact, forward-declare the source-backed nominals (`Pair`,
        // `Set`, `Array`, ...) now, before `registerSyntheticDelegateStubs` below
        // runs stub registrations that reference them in their signatures. When a
        // prebuilt library is used instead, `loadImports` above already defined
        // the real symbols, so these passes simply find nothing to do.
        var predeclaredEarlyHeaders: [DeclID: SymbolID] = [:]
        withSubPhaseTiming("predeclareBundledHeaders", timer: ctx.phaseTimer) {
            if ctx.options.emit.isJVM {
                for file in ast.sortedFiles {
                    guard ctx.needsEarlyJVMNominalHeaders(for: file.fileID) else { continue }
                    if let scope = fileScopes[file.fileID.rawValue] {
                        predeclareNominalTypeHeaders(file: file, ast: ast, symbols: symbols, scope: scope, sourceManager: ctx.sourceManager, diagnostics: ctx.diagnostics, interner: ctx.interner, into: &predeclaredEarlyHeaders)
                    }
                }
            }
            // Table-driven (`LeanBundledPredeclareRowInput.early`): the row order fixes SymbolID assignment.
            predeclareBundledEarlyHeaders(
                ast: ast, fileScopes: fileScopes, symbols: symbols, types: types,
                sourceManager: ctx.sourceManager, diagnostics: ctx.diagnostics,
                interner: ctx.interner, into: &predeclaredEarlyHeaders
            )
        }
        withSubPhaseTiming("mergeImportedStdlibSymbolsIntoBundledIndex", timer: ctx.phaseTimer) {
            if let stdlibModuleName = importDeferredWork.stdlibModuleName {
                bundledIndex = mergeImportedStdlibSymbolsIntoBundledIndex(
                    bundledIndex: bundledIndex,
                    stdlibModuleName: stdlibModuleName,
                    stdlibIndexSource: importDeferredWork.lazyLoaderState?.stdlibIndexSource,
                    precomputedMemberIndex: importDeferredWork.lazyLoaderState?.stdlibMemberIndex,
                    stdlibMemberKeys: importDeferredWork.stdlibMemberKeys,
                    symbols: symbols,
                    types: types,
                    interner: ctx.interner
                )
                importDeferredWork.lazyLoaderState?.bundledIndex = bundledIndex
                // STDLIB-SHARED-002: SemaModule was created before imported symbols were
                // merged into the bundled index, so update it before any type-checker
                // queries rely on source-backed stdlib declarations.
                sema.bundledIndex = bundledIndex
            }
        }
        initializeSourceBackedCloseableTypes(
            symbols: symbols,
            types: types,
            interner: ctx.interner,
            jvmSourceManager: ctx.options.emit.isJVM ? ctx.sourceManager : nil
        )

        if ctx.options.emit.isJVM && ctx.options.stdlibOnly {
            sema.isJVMStdlibBuild = true
            let coroutinesPackage = ["kotlin", "coroutines"].map(ctx.interner.intern)
            let contextName = ctx.interner.intern("CoroutineContext")
            let timePackage = ["kotlin", "time"].map(ctx.interner.intern)
            let timeSourceName = ctx.interner.intern("TimeSource")
            for file in ast.sortedFiles where ctx.sourceManager.origin(of: file.fileID) == .user {
                guard let scope = fileScopes[file.fileID.rawValue] else { continue }
                predeclareNominalTypeHeaders(file: file, ast: ast, symbols: symbols, scope: scope, sourceManager: ctx.sourceManager, diagnostics: ctx.diagnostics, interner: ctx.interner, into: &predeclaredEarlyHeaders)
                guard file.packageFQName == coroutinesPackage || file.packageFQName == timePackage else { continue }
                let name = file.packageFQName == coroutinesPackage ? contextName : timeSourceName
                for declaration in file.topLevelDecls {
                    guard let owner = predeclaredEarlyHeaders[declaration],
                          symbols.symbol(owner)?.name == name
                    else { continue }
                    predeclareNestedNominalTypeHeaders(
                        declID: declaration, ownerSymbol: owner, sourceFileID: file.fileID,
                        ast: ast, symbols: symbols, types: types, bindings: bindings, scope: scope, ctx: ctx
                    )
                }
            }
        }
        withSubPhaseTiming("registerSyntheticDelegateStubs", timer: ctx.phaseTimer) {
            if importDeferredWork.stdlibHasPrecomputedSyntheticStubs,
               restorePrecomputedStdlibSyntheticTypeSymbols(
                   symbols: symbols,
                   types: types,
                   interner: ctx.interner
               )
            {
                // The artifact owns these records; the registry would rebuild
                // the same symbols and re-decode their lazy metadata here.
            } else {
                registerSyntheticDelegateStubs(
                    symbols: symbols,
                    types: types,
                    interner: ctx.interner,
                    bundledIndex: bundledIndex,
                    nativeSourceIndex: ctx.options.emit.isJVM || ctx.options.target.isWasm ? .empty : sourceBundledIndex,
                    projectsCoroutineContextIsActive: ctx.jvmSemaImports?.projectsCoroutineContextIsActive == true,
                    jvmImports: ctx.options.emit.isJVM ? ctx.jvmSemaImports : nil,
                    isJVMTarget: ctx.options.emit.isJVM,
                    isWasmTarget: ctx.options.target.isWasm
                )
                if !ctx.options.emit.isJVM, !ctx.options.includeStdlib, ctx.options.stdlibLibraryPath == nil,
                   !ctx.sourceManager.fileIDs().contains(where: {
                       ctx.sourceManager.origin(of: $0) == .bundledStdlib
                   }) {
                    registerBootstrapStringComparison(
                        symbols: symbols, types: types, interner: ctx.interner
                    )
                }
            }
        }
        // Genuine primitive operators are compiler-owned even when a previously
        // generated stdlib artifact supplies the rest of the synthetic surface.
        let kotlinPkg = [ctx.interner.intern("kotlin")]
        registerSyntheticBooleanOperators(symbols: symbols, types: types, interner: ctx.interner, kotlinPkg: kotlinPkg)
        registerSyntheticStringOperators(symbols: symbols, types: types, interner: ctx.interner)
        registerSyntheticCharArithmetic(symbols: symbols, types: types, interner: ctx.interner, kotlinPkg: kotlinPkg)
        registerSyntheticArithmeticOperators(symbols: symbols, types: types, interner: ctx.interner, kotlinPkg: kotlinPkg)
        registerBootstrapDeprecatedNarrowCharConversions(
            symbols: symbols, types: types, interner: ctx.interner, kotlinPkg: kotlinPkg,
            sourceIndex: sourceBundledIndex
        )
        registerSyntheticIntegralBitwiseOperators(symbols: symbols, types: types, interner: ctx.interner, kotlinPkg: kotlinPkg)
        registerSyntheticIntegralShifts(symbols: symbols, types: types, interner: ctx.interner, kotlinPkg: kotlinPkg)
        // Apply imported class/interface layouts after synthetic bootstrap
        // registration and before bundled source headers are collected, so
        // imported vtable/itable slots can resolve against final symbols.
        withSubPhaseTiming("applyImportedLibraryDeferredWork", timer: ctx.phaseTimer) {
            withSubPhaseTiming("applyDeferredLayouts", timer: ctx.phaseTimer) {
                applyImportedLibraryDeferredWork(
                    importDeferredWork,
                    symbols: symbols,
                    types: types,
                    diagnostics: ctx.diagnostics,
                    interner: ctx.interner,
                    bundledIndex: bundledIndex
                )
            }
            withSubPhaseTiming("normalizeImportedMemberSignatures", timer: ctx.phaseTimer) {
                normalizeImportedLibraryMemberSignatures(
                    importDeferredWork,
                    symbols: symbols,
                    types: types,
                    diagnostics: ctx.diagnostics,
                    interner: ctx.interner
                )
            }
            withSubPhaseTiming("initializeSourceBackedCloseableTypes", timer: ctx.phaseTimer) {
                initializeSourceBackedCloseableTypes(
                    symbols: symbols,
                    types: types,
                    interner: ctx.interner,
                    jvmSourceManager: ctx.options.emit.isJVM ? ctx.sourceManager : nil
                )
            }
        }
        return (sema, fileScopes, predeclaredEarlyHeaders)
    }

    func run(_ ctx: CompilationContext) throws {
        guard let ast = ctx.ast else {
            throw CompilerPipelineError.invalidInput("No AST available for semantic analysis.")
        }

        let setupStart = ctx.phaseTimer.map { _ in DispatchTime.now().uptimeNanoseconds }
        let snapshot = ctx.stdlibSemaSnapshot.flatMap { $0.canRestoreSema(in: ast) ? $0 : nil }
        let reuseBundledHeaders = snapshot?.canRestoreHeaders(in: ast) == true
        let (sema, fileScopes, predeclaredEarlyHeaders) = if let snapshot {
            withSubPhaseTiming(
                reuseBundledHeaders ? "snapshot.restoreHeaders" : "snapshot.restorePredeclared",
                timer: ctx.phaseTimer
            ) {
                snapshot.restoreSema(phase: self, ctx: ctx, ast: ast, reuseBundledHeaders: reuseBundledHeaders)
            }
        } else if ctx.stdlibSemaSnapshot != nil {
            withSubPhaseTiming("snapshot.rejectedNamespace", timer: ctx.phaseTimer) {
                prepareModule(ctx: ctx, ast: ast)
            }
        } else {
            prepareModule(ctx: ctx, ast: ast)
        }
        let symbols = sema.symbols
        let types = sema.types
        let bindings = sema.bindings
        let bundledIndex = sema.bundledIndex
        if capturesImportedStdlibSnapshot {
            ctx.storeSema(sema)
            return
        }
        if let setupStart {
            ctx.phaseTimer?.recordSubPhase(
                "sema-setup", startTime: setupStart, endTime: DispatchTime.now().uptimeNanoseconds
            )
        }
        let filesToCollect = reuseBundledHeaders
            ? ast.sortedFiles.filter { snapshot?.contains($0.fileID) != true }
            : ast.sortedFiles
        withSubPhaseTiming("collectAllHeaders", timer: ctx.phaseTimer) {
            collectAllHeaders(
                ast: ast, fileScopes: fileScopes,
                symbols: symbols, types: types, bindings: bindings, ctx: ctx,
                predeclared: predeclaredEarlyHeaders,
                files: filesToCollect, bundledIndex: bundledIndex
            )
        }
        if !ctx.options.emit.isJVM, !ctx.options.includeStdlib, !ctx.options.stdlibOnly,
           ctx.options.stdlibLibraryPath == nil,
           ctx.sourceManager.fileIDs().contains(where: { ctx.sourceManager.origin(of: $0) == .bundledStdlib }) {
            registerMissingPartialSourceStringComparison(
                symbols: symbols, types: types, interner: ctx.interner,
                bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
            )
        }
        registerBuiltinArraySizeProperties(symbols: symbols, types: types, interner: ctx.interner)
        registerArrayReadIntrinsics(symbols: symbols, types: types, interner: ctx.interner)
        if sema.isJVMStdlibBuild {
            registerMissingJVMAbstractListMembers(
                symbols: symbols, types: types, interner: ctx.interner, producerIndex: bundledIndex
            )
        }
        if ctx.options.emit.isJVM {
            registerImportedJVMOutputStreamListFallback(symbols: symbols, types: types,
                interner: ctx.interner, jvmImports: ctx.jvmSemaImports)
        }
        registerMissingCInteropPointerFallbacks(
            symbols: symbols, types: types, interner: ctx.interner, sourceManager: ctx.sourceManager
        )
        registerCInteropPtrCompatibilityReplacements(sema: sema, sourceManager: ctx.sourceManager, interner: ctx.interner)
        registerMissingCInteropFreeFallbacks(
            symbols: symbols, types: types, interner: ctx.interner
        )
        registerMissingCInteropPointerConversionFallbacks(
            symbols: symbols, types: types, interner: ctx.interner, sourceManager: ctx.sourceManager
        )
        // Validate before normalization erases projections in function aliases.
        // Use the insertion-ordered kind snapshot without forcing alias bodies.
        for alias in symbols.symbolRecords(ofKind: .typeAlias)
        where !alias.flags.contains(.importedLibrary) {
            guard alias.declSite != nil,
                  let underlying = symbols.typeAliasUnderlyingType(for: alias.id) else { continue }
            TypeProjectionValidator(symbols: symbols, types: types, interner: ctx.interner,
                                    diagnostics: ctx.diagnostics, range: alias.declSite)
                .validate(type: underlying)
        }
        normalizeNestedTypeAliasUnderlyingTypes(symbols: symbols, types: types)
        registerMissingCInteropArrayCValuesFallbacks(
            symbols: symbols, types: types, interner: ctx.interner,
            bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
        )
        if !ctx.options.emit.isJVM {
            registerMissingStringByteInputStreamFallback(
                symbols: symbols, types: types, interner: ctx.interner,
                bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
            )
        }
        registerMissingWriterBufferedFallbacks(
            symbols: symbols, types: types, interner: ctx.interner,
            bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
        )
        registerMissingCInteropWideStringFallbacks(
            symbols: symbols, types: types, interner: ctx.interner,
            bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
        )
        registerMissingConcreteCInteropPointerElementOperators(
            symbols: symbols, types: types, interner: ctx.interner,
            bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
        )
        registerMissingCInteropNativeNullPointerFallback(
            symbols: symbols, types: types, interner: ctx.interner
        )
        registerMissingCInteropDeferFallback(
            symbols: symbols, types: types, interner: ctx.interner
        )
        if !ctx.options.emit.isJVM {
            registerReaderReadTextFallback(
                symbols: symbols, types: types, interner: ctx.interner,
                bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
            )
        }
        if !ctx.options.emit.isJVM && !ctx.options.target.isWasm {
            registerMissingReaderCopyToFallbacks(
                symbols: symbols, types: types, interner: ctx.interner,
                bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
            )
        }
        patchSourceBackedNativeUnhandledExceptionHookContract(
            symbols: symbols,
            interner: ctx.interner,
            bundledIndex: bundledIndex
        )
        initializeSourceBackedCloseableTypes(
            symbols: symbols,
            types: types,
            interner: ctx.interner,
            jvmSourceManager: ctx.options.emit.isJVM ? ctx.sourceManager : nil
        )
        if !ctx.options.emit.isJVM {
            registerByteArrayInputStreamFallbacks(
                symbols: symbols, types: types, interner: ctx.interner,
                bundledIndex: bundledIndex, sourceManager: ctx.sourceManager
            )
        }
        types.annotationInterfaceSymbol = symbols.lookupAll(
            fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern("Annotation")]
        ).first { symbols.symbol($0)?.kind == .interface }
        types.functionInterfaceSymbol = symbols.lookupAll(
            fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern("Function")]
        ).first { symbols.symbol($0)?.kind == .interface }
        types.arrayClassSymbol = symbols.lookupAll(
            fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern("Array")]
        ).first { symbols.symbol($0)?.kind == .class }
        bundledIndex.warnSyntheticOverlaps(
            symbols: symbols,
            types: types,
            diagnostics: ctx.diagnostics,
            interner: ctx.interner,
            sourceManager: ctx.sourceManager
        )
        assignCompilationModuleFQNames(
            symbols: symbols,
            moduleName: ctx.options.moduleName,
            interner: ctx.interner
        )
        withSubPhaseTiming("runValidationPasses", timer: ctx.phaseTimer) {
            runValidationPasses(ast: ast, symbols: symbols, bindings: bindings, types: types, ctx: ctx, sema: sema)
        }
        sema.finishImportedSourceVTableCompatibility?()
        sema.finishImportedSourceVTableCompatibility = nil
        if ctx.options.emit.isJVM {
            registerJvmSerializableSupertypes(
                symbols: symbols,
                types: types,
                interner: ctx.interner
            )
        }
        patchSourceBackedPreconditionContractEffects(
            symbols: symbols,
            types: types,
            interner: ctx.interner
        )
        sema.wellKnownSymbols = WellKnownSymbols(
            symbols: symbols,
            interner: ctx.interner,
            sourceManager: ctx.sourceManager
        )
        withSubPhaseTiming("runBodyAnalysis", timer: ctx.phaseTimer) {
            runBodyAnalysis(ast: ast, symbols: symbols, types: types, bindings: bindings, ctx: ctx)
        }
        ctx.storeSema(sema)
    }

    private func patchSourceBackedNativeUnhandledExceptionHookContract(
        symbols: SymbolTable,
        interner: StringInterner,
        bundledIndex: BundledDeclarationIndex
    ) {
        let nativePkg = ["kotlin", "native"].map(interner.intern)
        let functionName = interner.intern("processUnhandledException")
        guard bundledIndex.contains(ownerFQName: nativePkg, name: functionName, arity: 1),
              let functionSymbol = symbols.lookup(fqName: nativePkg + [functionName])
        else { return }
        if symbols.deferUntilAfterImportedShellMaterializes(functionSymbol, work: { [self] in
            patchSourceBackedNativeUnhandledExceptionHookContract(
                symbols: symbols,
                interner: interner,
                bundledIndex: bundledIndex
            )
        }) {
            return
        }
        guard let signature = symbols.functionSignature(for: functionSymbol) else {
            return
        }

        symbols.insertFlags([.throwingFunction], for: functionSymbol)
        guard !signature.canThrow else { return }
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: signature.receiverType,
                parameterTypes: signature.parameterTypes,
                returnType: signature.returnType,
                isSuspend: signature.isSuspend,
                canThrow: true,
                valueParameterSymbols: signature.valueParameterSymbols,
                valueParameterHasDefaultValues: signature.valueParameterHasDefaultValues,
                valueParameterIsVararg: signature.valueParameterIsVararg,
                valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn,
                hasStableParameterNames: signature.hasStableParameterNames,
                typeParameterSymbols: signature.typeParameterSymbols,
                reifiedTypeParameterIndices: signature.reifiedTypeParameterIndices,
                typeParameterUpperBounds: signature.typeParameterUpperBounds,
                typeParameterUpperBoundsList: signature.typeParameterUpperBoundsList,
                classTypeParameterCount: signature.classTypeParameterCount
            ),
            for: functionSymbol
        )
    }

    private func registerBuiltinArraySizeProperties(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        let names = KnownCompilerNames(interner: interner)
        let arrays = [
            names.kotlinArrayFQName,
            names.kotlinBooleanArrayFQName, names.kotlinByteArrayFQName, names.kotlinCharArrayFQName,
            names.kotlinDoubleArrayFQName, names.kotlinFloatArrayFQName, names.kotlinIntArrayFQName,
            names.kotlinLongArrayFQName, names.kotlinShortArrayFQName, names.kotlinUByteArrayFQName,
            names.kotlinUShortArrayFQName, names.kotlinUIntArrayFQName, names.kotlinULongArrayFQName,
        ]
        for fqName in arrays {
            guard let owner = symbols.lookupNominal(fqName: fqName) else { continue }
            let propertyFQName = fqName + [names.size]
            guard !symbols.lookupAll(fqName: propertyFQName).contains(where: { symbol in
                symbols.parentSymbol(for: symbol) == owner && symbols.symbol(symbol)?.kind == .property
            }) else { continue }

            // Array length is a built-in read-only property, even without a
            // stdlib artifact. A same-named extension function is not its getter.
            let property = symbols.define(
                kind: .property, name: names.size, fqName: propertyFQName,
                declSite: nil, visibility: .public, flags: [.synthetic]
            )
            guard symbols.symbol(property)?.kind == .property else { continue }
            symbols.setParentSymbol(owner, for: property)
            symbols.setExternalLinkName("__kk_array_size", for: property)
            symbols.setPropertyType(types.intType, for: property)
        }
    }

    private func registerJvmSerializableSupertypes(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let serializableFQName = ["java", "io", "Serializable"].map(interner.intern)
        guard let serializable = symbols.lookupAll(fqName: serializableFQName).first(where: { symbol in
            symbols.symbol(symbol)?.kind == .interface
        }) else {
            return
        }
        types.serializableInterfaceSymbol = serializable

        // JVM arrays are Serializable even though Kotlin's builtin array
        // declarations use compiler-provided storage and do not repeat every
        // JVM marker interface in their source declarations.
        let arrayTypeNames = [
            "Array", "BooleanArray", "ByteArray", "CharArray", "DoubleArray",
            "FloatArray", "IntArray", "LongArray", "ShortArray",
        ]
        for name in arrayTypeNames {
            let fqName = [interner.intern("kotlin"), interner.intern(name)]
            guard let arraySymbol = symbols.lookupAll(fqName: fqName).first(where: { symbol in
                symbols.symbol(symbol)?.kind == .class
            }) else {
                continue
            }
            var supertypes = symbols.directSupertypes(for: arraySymbol)
            if !supertypes.contains(serializable) {
                supertypes.append(serializable)
            }
            symbols.setDirectSupertypes(supertypes, for: arraySymbol)
            types.setNominalDirectSupertypes(supertypes, for: arraySymbol)
        }
    }

    func buildFileScopes(
        ast: ASTModule, symbols: SymbolTable, interner: StringInterner
    ) -> [Int32: FileScope] {
        let rootScope = PackageScope(parent: nil, symbols: symbols)
        var fileScopes: [Int32: FileScope] = [:]
        for file in ast.sortedFiles {
            let packageSymbol = definePackageSymbol(for: file, symbols: symbols, interner: interner)
            let packageScope = PackageScope(parent: rootScope, symbols: symbols)
            packageScope.insert(packageSymbol)
            fileScopes[file.fileID.rawValue] = FileScope(parent: packageScope, symbols: symbols)
        }
        return fileScopes
    }

    private func loadImports(
        ctx: CompilationContext, symbols: SymbolTable, types: TypeSystem
    ) -> (ImportedInlineFunctionStore, LibraryImportDeferredWork) {
        let diagnosticStart = ctx.diagnostics.diagnostics.count
        let importedInlineFunctions = ImportedInlineFunctionStore()
        let deferredWork = loadImportedLibrarySymbols(
            options: ctx.options, symbols: symbols, types: types,
            diagnostics: ctx.diagnostics, interner: ctx.interner,
            importedInlineFunctions: importedInlineFunctions,
            phaseTimer: ctx.phaseTimer
        )
        if KklibSemaSession.shouldCache(options: ctx.options), !ctx.diagnostics.hasError {
            KklibSemaSession.store(
                options: ctx.options,
                symbols: symbols,
                types: types,
                interner: ctx.interner,
                work: deferredWork,
                importDiagnostics: Array(ctx.diagnostics.diagnostics.dropFirst(diagnosticStart))
            )
        }
        return (importedInlineFunctions, deferredWork)
    }

    /// resolved and validated once, in `loadImportedLibrarySymbols`, from
    /// manifest.json; take it from there rather than re-reading and
    /// re-parsing that file here. A second, independent read had no
    /// diagnostic on failure (unlike the first) and would silently return
    /// `bundledIndex` unchanged, so any suppression that depends on it
    /// (e.g. source-backed coroutine and collection registrations) would fail
    /// open — registering a synthetic stub the artifact already provides, which
    /// then wins overload resolution as the more specific candidate.
    func mergeImportedStdlibSymbolsIntoBundledIndex(
        bundledIndex: BundledDeclarationIndex,
        stdlibModuleName: InternedString,
        stdlibIndexSource: IndexedLibrarySource? = nil,
        precomputedMemberIndex: PrecomputedBundledMemberIndex? = nil,
        stdlibMemberKeys: Set<BundledMemberKey>? = nil,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> BundledDeclarationIndex {
        if let precomputedMemberIndex {
            var updatedIndex = bundledIndex
            updatedIndex.insertImportedStdlibSymbols(
                keys: [],
                precomputedMemberIndex: precomputedMemberIndex
            )
            return updatedIndex
        }
        // A compact-indexed stdlib artifact already carries every member's
        // (owner, name, arity) key. Reading them straight from the index keeps
        // the merge from scanning (and thereby registering) ~31k shells just
        // to answer "an imported declaration exists here". The scan's other
        // job — re-parenting extension functions to their receiver — is
        // identical to the per-registration fixup the source performs when an
        // entry drains, so already- and not-yet-registered records are both
        // covered.
        if let stdlibMemberKeys {
            var updatedIndex = bundledIndex
            updatedIndex.insertImportedStdlibSymbols(
                keys: stdlibMemberKeys
            )
            return updatedIndex
        }
        if let stdlibIndexSource {
            var updatedIndex = bundledIndex
            updatedIndex.insertImportedStdlibSymbols(
                keys: stdlibIndexSource.memberKeys()
            )
            return updatedIndex
        }
        // Resolve each nominal FQName once, including receivers from other
        // modules and names shared with package records. Successful lookups
        // remain valid because new symbols append after existing candidates.
        var nominalSymbols: [[InternedString]: SymbolID] = [:]
        var missingNominals: [[InternedString]: Int] = [:]
        func nominalSymbol(for fqName: [InternedString]) -> SymbolID? {
            if let cached = nominalSymbols[fqName] { return cached }
            // Eager signature queries can create nominal placeholders while
            // merging. Retry misses after the symbol table grows.
            let symbolCount = symbols.count
            if missingNominals[fqName] == symbolCount { return nil }
            if let owner = symbols.lookupAll(fqName: fqName).first(where: { id in
                switch symbols.symbol(id)?.kind {
                case .class, .interface, .object, .enumClass, .annotationClass: true
                default: false
                }
            }) {
                nominalSymbols[fqName] = owner
                return owner
            }
            missingNominals[fqName] = symbolCount
            return nil
        }

        var importedStdlibKeys: Set<BundledMemberKey> = []
        // Imports can claim existing symbols out of definition order. Keep
        // allSymbols' original order so lazy placeholder creation has the
        // same effect on subsequent parent fixups.
        let moduleSymbols = symbols.symbols(inModule: stdlibModuleName).sorted { $0.rawValue < $1.rawValue }
        for id in moduleSymbols {
            guard let symbol = symbols.symbol(id), symbol.flags.contains(.importedLibrary) else { continue }
            guard let key = BundledDeclarationIndex.memberKey(
                for: symbol, symbolID: symbol.id, symbols: symbols, types: types, interner: interner
            ) else { continue }
            importedStdlibKeys.insert(key)

            // STDLIB-SHARED-012: Source-backed extension functions imported from a
            // stdlib artifact must be attached to their receiver nominal type so
            // collection/sequence member-call fallback resolution (which keys off
            // parentSymbol == owner) can find them.
            //
            // Member extensions (`fun T.m(...)` declared inside a nominal type)
            // must keep their declaring owner as parent: re-parenting them to
            // the extension receiver would erase the dispatch receiver owner
            // member-extension calls need for the [dispatch, extension, args]
            // calling convention.
            guard symbol.kind == .function else { continue }
            let receiverSymbol: SymbolID
            if let shape = symbols.importedMemberIndexShape(for: symbol.id) {
                guard let receiverFQName = shape.receiverOwnerFQName,
                      let owner = nominalSymbol(for: receiverFQName) else { continue }
                receiverSymbol = owner
            } else {
                guard let receiverType = symbols.functionSignature(for: symbol.id)?.receiverType,
                      let owner = BundledDeclarationIndex.receiverOwnerSymbol(for: receiverType, types: types)
                else { continue }
                receiverSymbol = owner
            }
            guard nominalSymbol(for: Array(symbol.fqName.dropLast())) == nil else { continue }
            attachReceiverForMemberLookup(receiverSymbol, to: symbol.id, symbols: symbols, interner: interner)
        }
        var updatedIndex = bundledIndex
        updatedIndex.insertImportedStdlibSymbols(keys: importedStdlibKeys)
        return updatedIndex
    }

    func collectAllHeaders(
        ast: ASTModule, fileScopes: [Int32: FileScope],
        symbols: SymbolTable, types: TypeSystem, bindings: BindingTable,
        ctx: CompilationContext,
        predeclared initialPredeclared: [DeclID: SymbolID] = [:],
        files: [ASTFile]? = nil,
        bundledIndex: BundledDeclarationIndex? = nil
    ) {
        let previousBundledIndex = BundledSyntheticStubRegistration.bundledIndex
        if let bundledIndex {
            BundledSyntheticStubRegistration.bundledIndex = bundledIndex
        }
        defer { BundledSyntheticStubRegistration.bundledIndex = previousBundledIndex }

        // Collect bundled/residual stdlib headers before user headers so that
        // source-backed stdlib declarations (e.g. `kotlin.experimental`
        // annotation classes) are registered before user signatures that
        // reference them are resolved inline during header collection. This
        // keeps resolution independent of the order in which the SourceManager
        // assigned file IDs (the driver injects bundled sources first, but test
        // harnesses may add user sources first).
        let orderedFiles = (files ?? ast.sortedFiles).sorted { lhs, rhs in
            let lhsBundled = ctx.sourceManager.origin(of: lhs.fileID)?.isBundledStdlib == true
            let rhsBundled = ctx.sourceManager.origin(of: rhs.fileID)?.isBundledStdlib == true
            if lhsBundled != rhsBundled {
                return lhsBundled
            }
            return lhs.fileID.rawValue < rhs.fileID.rawValue
        }
        let preparedHeaders = prepareFileHeaders(
            files: orderedFiles, arena: ast.arena,
            jobs: ctx.options.semaParallelEnabled ? ctx.frontendJobs : 1
        )
        // BUG-143: forward-declare every top-level nominal type first, so a
        // signature may reference a class/interface/object declared later in the
        // same file (or in a file collected later). Seeded with whatever
        // the early bundled nominal pass in `Phase.run` already predeclared;
        // `predeclareNominalTypeHeaders` skips declarations already present.
        var predeclared = initialPredeclared
        for file in orderedFiles {
            guard let fileScope = fileScopes[file.fileID.rawValue] else { continue }
            predeclareNominalTypeHeaders(
                file: file, ast: ast, symbols: symbols, scope: fileScope,
                sourceManager: ctx.sourceManager, diagnostics: ctx.diagnostics,
                interner: ctx.interner, into: &predeclared
            )
        }
        if let imports = ctx.jvmSemaImports {
            for (declaration, symbol) in predeclared {
                guard let file = ast.arena.decl(declaration)?.range.start.file,
                      imports.isPackagePrivateImportedClass(file: file),
                      let package = symbols.jvmFilePackages[file] else { continue }
                symbols.setJVMPackageAccess(package, for: symbol)
            }
        }
        for file in orderedFiles {
            guard let fileScope = fileScopes[file.fileID.rawValue] else { continue }
            for declID in file.topLevelDecls {
                guard let symbol = predeclared[declID] else { continue }
                predeclareNestedNominalTypeHeaders(
                    declID: declID, ownerSymbol: symbol, sourceFileID: file.fileID,
                    ast: ast, symbols: symbols, types: types, bindings: bindings,
                    scope: fileScope, ctx: ctx
                )
            }
        }
        resolveNumberClassSymbol(
            symbols: symbols,
            types: types,
            interner: ctx.interner
        )
        resolveUnitClassSymbol(
            symbols: symbols,
            types: types,
            interner: ctx.interner
        )

        for collectsTypeAliases in [true, false] {
            for (file, prepared) in zip(orderedFiles, preparedHeaders) {
                guard let fileScope = fileScopes[file.fileID.rawValue] else { continue }
                if collectsTypeAliases {
                    registerFileAnnotations(
                        file: file,
                        symbols: symbols,
                        diagnostics: ctx.diagnostics,
                        interner: ctx.interner
                    )
                }
                for header in collectsTypeAliases ? prepared.aliases : prepared.remaining {
                    let declID = header.declarationID
                    collectHeader(
                        declID: declID, file: file, ast: ast,
                        symbols: symbols, types: types, bindings: bindings,
                        scope: fileScope, sourceManager: ctx.sourceManager,
                        diagnostics: ctx.diagnostics, interner: ctx.interner,
                        ctx: ctx, predeclaredSymbol: predeclared[declID],
                        preparedDeclaration: header.declaration
                    )
                }
            }
        }
    }

    private func runValidationPasses(
        ast: ASTModule, symbols: SymbolTable, bindings: BindingTable,
        types: TypeSystem, ctx: CompilationContext, sema: SemaModule
    ) {
        for declID in bindings.declSymbols.keys {
            guard case let .classDecl(classDecl) = ast.arena.decl(declID) else { continue }
            registerPrimaryConstructorPropertyAnnotations(
                for: classDecl, ast: ast, symbols: symbols, types: types, bindings: bindings,
                sourceManager: ctx.sourceManager, diagnostics: ctx.diagnostics, interner: ctx.interner
            )
        }
        canonicalizeDeclarationAnnotations(ast: ast, bindings: bindings, symbols: symbols, types: types, interner: ctx.interner)
        resolveCallbackReceiverDslMarkers(ast: ast, bindings: bindings, symbols: symbols, types: types, interner: ctx.interner)
        sema.jvmClasspathStubFiles = ctx.jvmSemaImports?.importedSourceFileIDs ?? []
        withSubPhaseTiming("compilerPluginTransforms", timer: ctx.phaseTimer) {
            runCompilerPluginTransforms(
                ast: ast, symbols: symbols, types: types, bindings: bindings,
                sema: sema, ctx: ctx
            )
        }
        withSubPhaseTiming("bindInheritanceEdges", timer: ctx.phaseTimer) {
            bindInheritanceEdges(
                ast: ast, symbols: symbols, bindings: bindings, types: types,
                diagnostics: ctx.diagnostics, sourceManager: ctx.sourceManager, interner: ctx.interner
            )
        }
        withSubPhaseTiming("collectDataTypeGeneratedMembers", timer: ctx.phaseTimer) {
            collectDataTypeGeneratedMembersAfterInheritance(
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                types: types,
                interner: ctx.interner,
                diagnostics: ctx.diagnostics,
                includeInterfaceValueClassMembers: !ctx.options.emit.isJVM
            )
        }
        withSubPhaseTiming("registerChannelSendChannelSubtype", timer: ctx.phaseTimer) {
            registerChannelSendChannelSubtype(symbols: symbols, types: types, interner: ctx.interner)
        }
        withSubPhaseTiming("patchBundledAnnotationSupertype", timer: ctx.phaseTimer) {
            patchBundledAnnotationSupertype(
                symbols: symbols,
                types: types,
                interner: ctx.interner
            )
        }
        // Source MutableList inherits MutableIterable through MutableCollection.
        // Retain the direct compatibility edge only for legacy imported metadata.
        withSubPhaseTiming("patchImportedMutableListSupertypes", timer: ctx.phaseTimer) {
            patchImportedMutableListSupertypes(
                symbols: symbols,
                types: types,
                interner: ctx.interner
            )
        }
        withSubPhaseTiming("compilerPluginPostInheritanceTransforms", timer: ctx.phaseTimer) {
            runCompilerPluginPostInheritanceTransforms(
                ast: ast, symbols: symbols, types: types, bindings: bindings,
                sema: sema, ctx: ctx
            )
        }
        withSubPhaseTiming("registerAllEnumEntryDispatchFunctions", timer: ctx.phaseTimer) {
            registerAllEnumEntryDispatchFunctions(
                ast: ast,
                bindings: bindings,
                symbols: symbols,
                types: types,
                interner: ctx.interner
            )
        }
        let precompiledFiles = sema.jvmClasspathStubFiles
        withSubPhaseTiming("validateTypeParameterUpperBounds", timer: ctx.phaseTimer) {
            validateTypeParameterUpperBounds(
                symbols: symbols, types: types, interner: ctx.interner, diagnostics: ctx.diagnostics,
                precompiledFiles: precompiledFiles
            )
        }
        withSubPhaseTiming("validateTypeAliasCycles", timer: ctx.phaseTimer) {
            validateTypeAliasCycles(
                symbols: symbols, types: types, diagnostics: ctx.diagnostics
            )
        }
        withSubPhaseTiming("validateSealedHierarchy", timer: ctx.phaseTimer) {
            validateSealedHierarchy(
                ast: ast, symbols: symbols, bindings: bindings,
                diagnostics: ctx.diagnostics, interner: ctx.interner, sourceManager: ctx.sourceManager
            )
        }
        withSubPhaseTiming("validateClassDelegation", timer: ctx.phaseTimer) {
            validateClassDelegation(
                ast: ast, sourceManager: ctx.sourceManager, symbols: symbols, bindings: bindings, types: types,
                diagnostics: ctx.diagnostics, interner: ctx.interner
            )
        }
        if ctx.options.emit.isJVM {
            registerJVMFileMembers(symbols: symbols, types: types, interner: ctx.interner)
            do { try ctx.jvmSemaImports?.bind(in: ctx, sema: sema) }
            catch { ctx.diagnostics.error("KSWIFTK-JVM-0003", "Cannot bind JVM classpath: \(error)", range: nil) }
        }
        withSubPhaseTiming("validateAbstractOverrides", timer: ctx.phaseTimer) {
            validateAbstractOverrides(
                ast: ast, symbols: symbols, bindings: bindings, types: types,
                diagnostics: ctx.diagnostics, interner: ctx.interner,
                importedFiles: ctx.jvmSemaImports?.declarationFiles ?? []
            )
        }
        withSubPhaseTiming("validateDiamondOverrides", timer: ctx.phaseTimer) {
            validateDiamondOverrides(
                ast: ast, symbols: symbols, bindings: bindings,
                diagnostics: ctx.diagnostics, interner: ctx.interner,
                importedFiles: ctx.jvmSemaImports?.declarationFiles ?? []
            )
        }
        // Expect/actual links must exist before override validation: the
        // covariance checks compare return types across the expect/actual
        // boundary (e.g. Okio's `expect class Buffer` overriding
        // `fun emit(): BufferedSink` with `emit(): Buffer`), and the
        // nominal-subtype walk only bridges those symbols through the links
        // this phase establishes.
        let expectActualCandidates = withSubPhaseTiming("validateExpectActualMatching", timer: ctx.phaseTimer) {
            let candidates = ExpectActualCandidates(symbols: symbols)
            validateExpectActualMatching(
                ast: ast,
                symbols: symbols,
                types: types,
                diagnostics: ctx.diagnostics,
                interner: ctx.interner,
                commonModuleMode: ctx.options.isCommonModule,
                candidates: candidates,
                deferredInferredTypePairs: &ctx.deferredExpectActualTypePairs
            )
            return candidates
        }
        withSubPhaseTiming("validateOpenFinalOverride", timer: ctx.phaseTimer) {
            validateOpenFinalOverride(
                ast: ast, symbols: symbols, bindings: bindings, types: types,
                diagnostics: ctx.diagnostics, interner: ctx.interner,
                compilationModuleName: ctx.options.moduleName,
                importedFiles: ctx.jvmSemaImports?.declarationFiles ?? []
            )
        }
        withSubPhaseTiming("validateAnnotationTargets", timer: ctx.phaseTimer) {
            validateAnnotationTargets(
                ast: ast,
                symbols: symbols,
                types: types,
                bindings: bindings,
                diagnostics: ctx.diagnostics,
                interner: ctx.interner,
                sourceManager: ctx.sourceManager,
                jvmTarget: ctx.options.emit.isJVM ? ctx.options.jvmTarget : nil
            )
        }
        withSubPhaseTiming("validateJsExportDeclarations", timer: ctx.phaseTimer) {
            validateJsExportDeclarations(
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                types: types,
                diagnostics: ctx.diagnostics,
                interner: ctx.interner,
                globalOptInMarkerNames: ctx.options.optInMarkerNames
            )
        }
        withSubPhaseTiming("validateJsStaticDeclarations", timer: ctx.phaseTimer) {
            validateJsStaticDeclarations(
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: ctx.diagnostics,
                interner: ctx.interner,
                globalOptInMarkerNames: ctx.options.optInMarkerNames
            )
        }
        withSubPhaseTiming("validateExperimentalTypeInferenceOptIn", timer: ctx.phaseTimer) {
            validateExperimentalTypeInferenceOptIn(
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: ctx.diagnostics
            )
        }
        withSubPhaseTiming("validateExperimentalVersionOverloadingOptIn", timer: ctx.phaseTimer) {
            validateExperimentalVersionOverloadingOptIn(
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: ctx.diagnostics,
                interner: ctx.interner,
                options: ctx.options
            )
        }
        withSubPhaseTiming("validateConstructorDelegation", timer: ctx.phaseTimer) {
            validateConstructorDelegation(ast: ast, symbols: symbols, diagnostics: ctx.diagnostics)
        }
        withSubPhaseTiming("validateDeclarationPositions", timer: ctx.phaseTimer) {
            validateDeclarationPositions(
                ast: ast, symbols: symbols, bindings: bindings, types: types,
                diagnostics: ctx.diagnostics, interner: ctx.interner,
                sourceManager: ctx.sourceManager,
                expectActualCandidates: expectActualCandidates,
                fullValueClassesEnabled: ctx.options.fullValueClassesEnabled
            )
        }
        withSubPhaseTiming("validateDeclarationSiteVariance", timer: ctx.phaseTimer) {
            validateDeclarationSiteVariance(
                ast: ast, symbols: symbols, bindings: bindings,
                types: types, diagnostics: ctx.diagnostics, interner: ctx.interner,
                sourceManager: ctx.sourceManager
            )
        }
        withSubPhaseTiming("synthesizeClassDelegationForwardingMethodSymbols", timer: ctx.phaseTimer) {
            synthesizeClassDelegationForwardingMethodSymbols(
                ast: ast, symbols: symbols, bindings: bindings,
                types: types, interner: ctx.interner
            )
        }
        // KUU-655: after delegation forwarders exist (so a `by`-delegated
        // interface method's forwarder inherits its defaults too), before
        // vtable/itable layout (layout only keys off arity/suspend, not
        // default flags, so ordering relative to it doesn't matter).
        withSubPhaseTiming("inheritDefaultArgumentValuesForOverrides", timer: ctx.phaseTimer) {
            inheritDefaultArgumentValuesForOverrides(symbols: symbols, types: types)
        }
        withSubPhaseTiming("inheritOperatorModifierForOverrides", timer: ctx.phaseTimer) {
            inheritOperatorModifierForOverrides(symbols: symbols, types: types, sourceManager: ctx.sourceManager)
        }
        withSubPhaseTiming("inheritInfixModifierForOverrides", timer: ctx.phaseTimer) {
            inheritInfixModifierForOverrides(symbols: symbols, types: types)
        }
        withSubPhaseTiming("synthesizeNominalLayouts", timer: ctx.phaseTimer) {
            synthesizeNominalLayouts(
                symbols: symbols, types: types,
                interner: ctx.interner, diagnostics: ctx.diagnostics,
                bundledSourceFileIDs: Set(ctx.sourceManager.fileIDs().filter {
                    ctx.sourceManager.origin(of: $0)?.isBundledStdlib == true
                }.map(\.rawValue))
            )
        }
        withSubPhaseTiming("attachCompilerMetadataAnnotations", timer: ctx.phaseTimer) {
            let importedJVMFiles = ctx.jvmSemaImports?.importedSourceFileIDs ?? []
            attachCompilerMetadataAnnotations(
                symbols: symbols,
                types: types,
                moduleName: ctx.options.moduleName,
                interner: ctx.interner,
                excludingFiles: importedJVMFiles
            )
        }
    }

    private func runBodyAnalysis(
        ast: ASTModule, symbols: SymbolTable, types: TypeSystem,
        bindings: BindingTable, ctx: CompilationContext
    ) {
        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                analyzeBody(
                    declID: declID, ast: ast, symbols: symbols, types: types,
                    bindings: bindings, diagnostics: ctx.diagnostics, interner: ctx.interner
                )
            }
        }
    }
}
