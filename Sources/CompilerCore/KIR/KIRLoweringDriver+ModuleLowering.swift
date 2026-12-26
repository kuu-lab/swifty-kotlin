
import Foundation

extension KIRLoweringDriver {
    func lowerModule(
        ast: ASTModule,
        sema: SemaModule,
        compilationCtx: CompilationContext
    ) -> KIRModule {
        withSubPhaseTiming("moduleSetup", timer: compilationCtx.phaseTimer) {
            ctx.resetModuleState()
            for file in ast.sortedFiles {
                let path = compilationCtx.sourceManager.path(of: file.fileID)
                guard !path.isEmpty, !path.hasPrefix("__bundled_") else { continue }
                let fileStem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                guard let firstCharacter = fileStem.first else { continue }
                let facadeName = firstCharacter.uppercased() + String(fileStem.dropFirst()) + "Kt"
                let packageName = file.packageFQName.map(compilationCtx.interner.resolve).joined(separator: ".")
                ctx.lambdaEnclosingClassNamesByFileID[file.fileID] = packageName.isEmpty
                    ? facadeName
                    : "\(packageName).\(facadeName)"
            }
            ctx.lazyThreadSafetyMode = compilationCtx.options.lazyThreadSafetyMode
            ctx.assertionsMode = compilationCtx.options.assertionsMode
            ctx.initializeSyntheticLambdaSymbolAllocator(
                sema: sema,
                stdlibOnly: compilationCtx.options.stdlibOnly
            )
        }
        let arena = KIRArena()
        var files: [KIRFile] = []
        let propertyConstantInitializers = withSubPhaseTiming("propertyConstantInitializers", timer: compilationCtx.phaseTimer) {
            let sourceByFileID = buildSourceByFileID(ast: ast, compilationCtx: compilationCtx)
            return constantCollector.collectPropertyConstantInitializers(
                ast: ast,
                sema: sema,
                interner: compilationCtx.interner,
                sourceByFileID: sourceByFileID
            )
        }
        let shared = KIRLoweringSharedContext(
            ast: ast,
            sema: sema,
            arena: arena,
            interner: compilationCtx.interner,
            propertyConstantInitializers: propertyConstantInitializers
        )
        withSubPhaseTiming("functionDefaultArguments", timer: compilationCtx.phaseTimer) {
            ctx.setFunctionDefaultArguments(callSupportLowerer.collectFunctionDefaultArgumentExpressions(
                ast: ast,
                sema: sema
            ))
        }
        var allTopLevelInitInstructions: KIRLoweringEmitContext = []

        var delegateStorageSymbolByPropertySymbol: [SymbolID: SymbolID] = [:]

        // Enable with -Xfrontend time-phases -Xfrontend time-kir-files.
        // No path/content hashing or arena snapshots occur in the default mode.
        // Child elapsed time excludes identity hashing; the aggregate includes it.
        let sourceFileTimer = compilationCtx.options.frontendFlags.contains("time-kir-files")
            ? compilationCtx.phaseTimer : nil
        let skippedBundledFiles = withSubPhaseTiming("skippedBundledFiles", timer: compilationCtx.phaseTimer) {
            var skipped: [ASTFile] = []
            for file in ast.sortedFiles where shouldSkipBundledFileForOutput(file, compilationCtx: compilationCtx) {
                skipped.append(file)
            }
            markSkippedBundledObjectLazyInitsOmitted(skippedFiles: skipped, shared: shared)
            if let sourceFileTimer {
                for file in skipped {
                    let now = DispatchTime.now().uptimeNanoseconds
                    sourceFileTimer.recordSubPhase(
                        sourceFileTimingLabel(file: file, sourceManager: compilationCtx.sourceManager,
                                              skipped: true, declarations: 0, expressions: 0, fileDeclarations: 0),
                        startTime: now, endTime: now
                    )
                }
            }
            return skipped
        }
        let skippedBundledFileIDs = Set(skippedBundledFiles.map { $0.fileID.rawValue })
        // Keep the aggregate record; optional child records describe the serial file work.
        withSubPhaseTiming("lowerSourceFiles", timer: compilationCtx.phaseTimer) {
            for file in ast.sortedFiles {
                guard !skippedBundledFileIDs.contains(file.fileID.rawValue) else { continue }
                let before = sourceFileTimer.map { _ in
                    (declarations: arena.declarations.count, expressions: arena.expressions.count,
                     start: DispatchTime.now().uptimeNanoseconds)
                }
                let declIDs = lowerTopLevelDecls(
                    file: file,
                    shared: shared,
                    compilationCtx: compilationCtx,
                    allTopLevelInitInstructions: &allTopLevelInitInstructions,
                    delegateStorageSymbolByPropertySymbol: &delegateStorageSymbolByPropertySymbol
                )
                files.append(KIRFile(fileID: file.fileID, decls: declIDs))
                if let sourceFileTimer, let before {
                    let end = DispatchTime.now().uptimeNanoseconds
                    sourceFileTimer.recordSubPhase(
                        sourceFileTimingLabel(
                            file: file, sourceManager: compilationCtx.sourceManager, skipped: false,
                            declarations: arena.declarations.count - before.declarations,
                            expressions: arena.expressions.count - before.expressions,
                            fileDeclarations: declIDs.count
                        ),
                        startTime: before.start, endTime: end
                    )
                }
            }
        }

        withSubPhaseTiming("synthesizeCompanionsAndEnumHelpers", timer: compilationCtx.phaseTimer) {
            let syntheticCompanionDecls = synthesizeReferencedSyntheticCompanions(shared: shared)
            if !syntheticCompanionDecls.isEmpty, let firstFile = files.first {
                files[0] = KIRFile(fileID: firstFile.fileID, decls: firstFile.decls + syntheticCompanionDecls)
            }

            // Bundled stdlib files skipped from output can still be referenced by
            // enum constructor-property reads (e.g. `CpuArchitecture.ARM64.bitness`),
            // which are emitted as `$enumConstructorProperty$` placeholder calls.
            // The matching helper is only synthesized while lowering the enum's
            // ClassDecl, so skipped files leave the placeholder dangling all the
            // way to an unresolved-symbol link error. Synthesize helpers for the
            // skipped enums whose placeholders are actually called.
            synthesizeSkippedBundledEnumConstructorPropertyHelpers(
                skippedFiles: skippedBundledFiles,
                files: &files,
                shared: shared,
                compilationCtx: compilationCtx
            )

            let uninitializedCompanionDeclIDs = synthesizeUninitializedCompanionHandles(
                shared: shared
            )
            if !uninitializedCompanionDeclIDs.isEmpty {
                files.append(KIRFile(fileID: .invalid, decls: uninitializedCompanionDeclIDs))
            }
        }
        // Object and companion handles must exist before any top-level
        // initializer can trigger their lazy bodies. Keep these allocation-only
        // calls ahead of user-visible property initialization.
        var orderedTopLevelInitInstructions: KIRLoweringEmitContext = []
        withSubPhaseTiming("prepareInitializerCalls", timer: compilationCtx.phaseTimer) {
            appendCompanionInitializerCalls(
                arena: arena, sema: sema,
                allTopLevelInitInstructions: &orderedTopLevelInitInstructions
            )

            appendImportedLibraryInitializerCalls(
                arena: arena,
                sema: sema,
                interner: compilationCtx.interner,
                allTopLevelInitInstructions: &orderedTopLevelInitInstructions
            )
        }

        // Serialized `.klib` bodies: materialize imported functions, ctors,
        // accessors, member fields and singleton init into this arena so the
        // calls lowered above resolve to real definitions. A klib is a
        // dependency — its top-level initializers run before the consumer's
        // own, but after `.kklib` stubs and object pre-allocations.
        withSubPhaseTiming("lowerImportedKlibs", timer: compilationCtx.phaseTimer) {
            for loadedKlib in sema.klibModules {
                let lowerer = KlibBodyLowerer(
                    loaded: loadedKlib,
                    driver: self,
                    sema: sema,
                    arena: arena,
                    interner: compilationCtx.interner,
                    diagnostics: compilationCtx.diagnostics
                )
                let klibResult = lowerer.lowerModule()
                if let klibFile = klibResult.file {
                    files.append(klibFile)
                }
                orderedTopLevelInitInstructions.appendRelocatingLabels(
                    contentsOf: klibResult.topLevelInitInstructions
                )
            }
        }
        withSubPhaseTiming("synthesizeLibraryInitializer", timer: compilationCtx.phaseTimer) {
            orderedTopLevelInitInstructions.appendRelocatingLabels(
                contentsOf: allTopLevelInitInstructions
            )

            if case .library = compilationCtx.options.emit,
               !allTopLevelInitInstructions.isEmpty || !ctx.allReflectionInitializers().isEmpty {
                let symbol = ctx.allocateSyntheticGeneratedSymbol()
                let name = compilationCtx.interner.intern(
                    "__kk_library_top_level_init_\(compilationCtx.options.moduleName)"
                )
                var body: KIRLoweringEmitContext = [.beginBlock]
                for initializer in ctx.allReflectionInitializers() {
                    let result = arena.appendTemporary(type: sema.types.unitType)
                    body.append(.call(
                        symbol: initializer.symbol, callee: initializer.name,
                        arguments: [], result: result, canThrow: false
                    ))
                }
                body.appendRelocatingLabels(contentsOf: allTopLevelInitInstructions)
                body.append(.returnUnit)
                body.append(.endBlock)
                _ = arena.appendDecl(.function(KIRFunction(
                    symbol: symbol,
                    name: name,
                    params: [],
                    returnType: sema.types.unitType,
                    body: body.instructions,
                    isSuspend: false,
                    isInline: false,
                    instructionLocations: body.instructionLocations
                )))
            }
        }

        withSubPhaseTiming("finalizeTopLevelInitializers", timer: compilationCtx.phaseTimer) {
            emitSyntheticTopLevelExternalPropertyInitializers(
                arena: arena,
                sema: sema,
                interner: compilationCtx.interner,
                allTopLevelInitInstructions: &orderedTopLevelInitInstructions
            )

            postProcessTopLevelInitializersAndDelegates(
                ast: ast,
                sema: sema,
                compilationCtx: compilationCtx,
                arena: arena,
                allTopLevelInitInstructions: orderedTopLevelInitInstructions,
                delegateStorageSymbolByPropertySymbol: delegateStorageSymbolByPropertySymbol
            )
        }
        withSubPhaseTiming("finalizeGeneratedDeclarations", timer: compilationCtx.phaseTimer) {
            emitAnnotationFactories(shared: shared, compilationCtx: compilationCtx)
            resolveDeferredObjectLazyInitGuards(arena: arena)
            registerImportedEnumEnsureInitializers(sema: sema, interner: compilationCtx.interner)
            insertEnumLazyInitTriggers(arena: arena, sema: sema, interner: compilationCtx.interner)
        }
        let module = KIRModule(files: files, arena: arena)
        module.arena.callableValueInfoByExprID = ctx.callableValueInfoByExprID
        module.arena.receiverFirstLauncherLambdaSymbols = ctx.receiverFirstLauncherLambdaSymbols
        return module
    }

    private func synthesizeSkippedBundledEnumConstructorPropertyHelpers(
        skippedFiles: [ASTFile],
        files: inout [KIRFile],
        shared: KIRLoweringSharedContext,
        compilationCtx: CompilationContext
    ) {
        guard !skippedFiles.isEmpty else { return }
        let sema = shared.sema
        let ast = shared.ast
        let arena = shared.arena
        let interner = compilationCtx.interner
        let prefixes = [EnumPropertyHelperNames.getterPrefix, EnumPropertyHelperNames.setterPrefix]

        var neededOwnerIDs = Set<Int32>()
        for decl in arena.declarations {
            guard case let .function(function) = decl else { continue }
            for instruction in function.body {
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { continue }
                let calleeName = interner.resolve(callee)
                guard let prefix = prefixes.first(where: { calleeName.hasPrefix($0) }) else { continue }
                let remainder = calleeName.dropFirst(prefix.count)
                guard let separatorIndex = remainder.firstIndex(of: "$"),
                      let ownerID = Int32(remainder[..<separatorIndex])
                else { continue }
                neededOwnerIDs.insert(ownerID)
            }
        }
        guard !neededOwnerIDs.isEmpty else { return }

        for file in skippedFiles {
            var helperDeclIDs: [KIRDeclID] = []
            // Enums can be nested under objects/interfaces too, so walk the
            // whole declaration tree rather than top-level classes only.
            func synthesizeIfNeeded(declID: DeclID) {
                guard let decl = ast.arena.decl(declID) else { return }
                var deeper: [DeclID] = []
                switch decl {
                case let .classDecl(classDecl):
                    if let symbol = sema.bindings.declSymbols[declID],
                       neededOwnerIDs.contains(symbol.rawValue)
                    {
                        helperDeclIDs.append(contentsOf: synthesizeEnumConstructorPropertyHelperFunctions(
                            classDecl: classDecl,
                            ownerSymbol: symbol,
                            shared: shared,
                            compilationCtx: compilationCtx
                        ))
                    }
                    deeper = classDecl.nestedClasses + classDecl.nestedObjects
                    if let companionDeclID = classDecl.companionObject {
                        deeper.append(companionDeclID)
                    }
                case let .objectDecl(objectDecl):
                    deeper = objectDecl.nestedClasses + objectDecl.nestedObjects
                case let .interfaceDecl(interfaceDecl):
                    deeper = interfaceDecl.nestedClasses + interfaceDecl.nestedObjects
                    if let companionDeclID = interfaceDecl.companionObject {
                        deeper.append(companionDeclID)
                    }
                default:
                    break
                }
                for nestedDeclID in deeper {
                    synthesizeIfNeeded(declID: nestedDeclID)
                }
            }
            for declID in file.topLevelDecls {
                synthesizeIfNeeded(declID: declID)
            }
            if !helperDeclIDs.isEmpty {
                files.append(KIRFile(fileID: file.fileID, decls: helperDeclIDs))
            }
        }
    }

    private func markSkippedBundledObjectLazyInitsOmitted(
        skippedFiles: [ASTFile],
        shared: KIRLoweringSharedContext
    ) {
        guard !skippedFiles.isEmpty else { return }
        let ast = shared.ast
        let sema = shared.sema

        func markObject(_ declID: DeclID) {
            guard let symbol = sema.bindings.declSymbols[declID] else { return }
            ctx.markObjectLazyInitOmitted(for: symbol)
        }

        func walk(_ declID: DeclID) {
            guard let decl = ast.arena.decl(declID) else { return }
            switch decl {
            case let .objectDecl(objectDecl):
                markObject(declID)
                for nestedID in objectDecl.nestedClasses + objectDecl.nestedObjects {
                    walk(nestedID)
                }
            case let .classDecl(classDecl):
                var nestedIDs = classDecl.nestedClasses + classDecl.nestedObjects
                if let companionID = classDecl.companionObject {
                    nestedIDs.append(companionID)
                }
                if let companionBlockID = classDecl.companionBlockObject {
                    nestedIDs.append(companionBlockID)
                }
                for entry in classDecl.enumEntries {
                    nestedIDs.append(contentsOf: entry.nestedClasses)
                }
                for nestedID in nestedIDs {
                    walk(nestedID)
                }
            case let .interfaceDecl(interfaceDecl):
                var nestedIDs = interfaceDecl.nestedClasses + interfaceDecl.nestedObjects
                if let companionID = interfaceDecl.companionObject {
                    nestedIDs.append(companionID)
                }
                if let companionBlockID = interfaceDecl.companionBlockObject {
                    nestedIDs.append(companionBlockID)
                }
                for nestedID in nestedIDs {
                    walk(nestedID)
                }
            case let .enumEntryDecl(entry):
                for nestedID in entry.nestedClasses {
                    walk(nestedID)
                }
            default:
                break
            }
        }

        for file in skippedFiles {
            for declID in file.topLevelDecls {
                walk(declID)
            }
        }
    }

    // Full hashes keep phase labels whitespace-free without exposing absolute paths.
    // The path hash is SHA-256 of the exact SourceManager path's UTF-8 bytes.
    private func sourceFileTimingLabel(
        file: ASTFile, sourceManager: SourceManager, skipped: Bool,
        declarations: Int, expressions: Int, fileDeclarations: Int
    ) -> String {
        let path = FileFingerprint.sha256Hex(Data(sourceManager.path(of: file.fileID).utf8))
        let source = FileFingerprint.sha256Hex(sourceManager.contents(of: file.fileID))
        let status = skipped ? "skipped" : "lowered"
        return "sourceFile.\(status).id\(file.fileID.rawValue).path\(path).sha\(source)"
            + ".decl\(declarations).expr\(expressions).fileDecl\(fileDeclarations)"
    }

    func shouldSkipBundledFileForOutput(
        _ file: ASTFile,
        compilationCtx: CompilationContext
    ) -> Bool {
        guard compilationCtx.sourceManager.origin(of: file.fileID)?.isBundledStdlib == true else {
            return false
        }

        if compilationCtx.options.stdlibOnly {
            return false
        }

        switch compilationCtx.options.emit {
        case .kirDump:
            return true
        case .executable, .object, .llvmIR, .library, .jvmClass, .jvmJar, .dex, .apk:
            // Source-backed library calls need the same bundled definitions as
            // executables. Without bodies or imported link names, codegen falls
            // back to bare declaration names that no consumer can resolve.
            return false
        }
    }

    private func buildSourceByFileID(
        ast: ASTModule, compilationCtx: CompilationContext
    ) -> [Int32: String] {
        var result: [Int32: String] = [:]
        for file in ast.files {
            let contents = compilationCtx.sourceManager.contents(of: file.fileID)
            result[file.fileID.rawValue] = String(data: contents, encoding: .utf8) ?? ""
        }
        return result
    }


    private func lowerTopLevelDecls(
        file: ASTFile,
        shared: KIRLoweringSharedContext,
        compilationCtx: CompilationContext,
        allTopLevelInitInstructions: inout KIRLoweringEmitContext,
        delegateStorageSymbolByPropertySymbol: inout [SymbolID: SymbolID]
    ) -> [KIRDeclID] {
        let ast = shared.ast
        let sema = shared.sema
        let arena = shared.arena

        var declIDs: [KIRDeclID] = []
        for declID in file.topLevelDecls {
            guard let decl = ast.arena.decl(declID),
                  let symbol = sema.bindings.declSymbols[declID]
            else {
                continue
            }

            switch decl {
            case let .classDecl(classDecl):
                if sema.symbols.symbol(symbol)?.kind == .enumClass,
                   sema.symbols.symbol(symbol)?.flags.contains(.expectDeclaration) == true
                {
                    continue
                }
                declIDs.append(contentsOf: lowerTopLevelClassDecl(
                    classDecl,
                    symbol: symbol,
                    shared: shared,
                    compilationCtx: compilationCtx
                ))

            case let .interfaceDecl(interfaceDecl):
                declIDs.append(contentsOf: lowerTopLevelInterfaceDecl(
                    interfaceDecl, symbol: symbol, shared: shared,
                    compilationCtx: compilationCtx
                ))

            case let .objectDecl(objectDecl):
                declIDs.append(contentsOf: lowerTopLevelObjectDecl(
                    objectDecl, symbol: symbol, shared: shared,
                    compilationCtx: compilationCtx
                ))

            case let .funDecl(function):
                if sema.unreachableTopLevelFunctionDecls.contains(declID) { continue }
                declIDs.append(contentsOf: lowerTopLevelFunDecl(
                    function,
                    symbol: symbol,
                    shared: shared,
                    compilationCtx: compilationCtx
                ))

            case let .propertyDecl(propertyDecl):
                declIDs.append(contentsOf: lowerTopLevelPropertyDecl(
                    propertyDecl, symbol: symbol,
                    shared: shared, compilationCtx: compilationCtx,
                    allTopLevelInitInstructions: &allTopLevelInitInstructions,
                    delegateStorageSymbolByPropertySymbol: &delegateStorageSymbolByPropertySymbol
                ))

            case .typeAliasDecl:
                let kirID = arena.appendDecl(.nominalType(KIRNominalType(symbol: symbol)))
                declIDs.append(kirID)

            case .enumEntryDecl:
                let kirID = arena.appendDecl(.global(KIRGlobal(symbol: symbol, type: sema.types.anyType)))
                declIDs.append(kirID)
            }
        }
        return declIDs
    }


    private func lowerTopLevelInterfaceDecl(
        _ interfaceDecl: InterfaceDecl,
        symbol: SymbolID,
        shared: KIRLoweringSharedContext,
        compilationCtx: CompilationContext
    ) -> [KIRDeclID] {
        let arena = shared.arena
        var ifaceNestedObjects = interfaceDecl.nestedObjects
        if let companionDeclID = interfaceDecl.companionObject {
            ifaceNestedObjects.append(companionDeclID)
        }
        var declIDs = synthesizeCompanionInitializerIfNeeded(
            companionDeclID: interfaceDecl.companionObject,
            ownerSymbol: symbol,
            shared: shared
        )
        let (directMembers, allDecls) = memberLowerer.lowerMemberDecls(
            memberFunctions: interfaceDecl.memberFunctions,
            memberProperties: interfaceDecl.memberProperties,
            nestedClasses: interfaceDecl.nestedClasses,
            nestedObjects: ifaceNestedObjects,
            shared: shared,
            compilationCtx: compilationCtx,
            isInterfaceContext: true
        )
        let kirID = arena.appendDecl(.nominalType(KIRNominalType(symbol: symbol, memberDecls: directMembers)))
        declIDs.append(kirID)
        declIDs.append(contentsOf: allDecls)
        declIDs.append(contentsOf: synthesizeNominalReflectionInitializer(
            ownerSymbol: symbol,
            ownerName: interfaceDecl.name,
            ownerRange: interfaceDecl.range,
            shared: shared
        ))
        lowerNestedClassConstructors(
            nestedDecls: interfaceDecl.nestedClasses + ifaceNestedObjects,
            shared: shared,
            compilationCtx: compilationCtx,
            declIDs: &declIDs
        )
        return declIDs
    }


    private func lowerTopLevelObjectDecl(
        _ objectDecl: ObjectDecl,
        symbol: SymbolID,
        shared: KIRLoweringSharedContext,
        compilationCtx: CompilationContext
    ) -> [KIRDeclID] {
        let sema = shared.sema
        let arena = shared.arena
        let (directMembers, allDecls) = memberLowerer.lowerMemberDecls(
            memberFunctions: objectDecl.memberFunctions,
            memberProperties: objectDecl.memberProperties,
            nestedClasses: objectDecl.nestedClasses,
            nestedObjects: objectDecl.nestedObjects,
            shared: shared,
            compilationCtx: compilationCtx
        )
        let forwardingDecls = synthesizeClassDelegationForwardingMethods(
            classSymbol: symbol, shared: shared, compilationCtx: compilationCtx
        ) + synthesizeClassDelegationForwardingPropertyAccessors(
            classSymbol: symbol, shared: shared, compilationCtx: compilationCtx
        )
        let kirID = arena.appendDecl(.nominalType(KIRNominalType(
            symbol: symbol, memberDecls: directMembers + forwardingDecls
        )))
        var declIDs = [kirID]
        declIDs.append(contentsOf: allDecls)
        declIDs.append(contentsOf: forwardingDecls)
        declIDs.append(contentsOf: synthesizeNominalReflectionInitializer(
            ownerSymbol: symbol,
            ownerName: objectDecl.name,
            ownerRange: objectDecl.range,
            shared: shared
        ))
        lowerNestedClassConstructors(
            nestedDecls: objectDecl.nestedClasses + objectDecl.nestedObjects,
            shared: shared,
            compilationCtx: compilationCtx,
            declIDs: &declIDs
        )

        // Every source-backed top-level object needs a global slot for its
        // singleton heap pointer. Without it, an object crossing an Any
        // boundary is lowered as an unresolved symbol reference and reaches
        // the runtime as the raw zero value instead of a registered handle.
        let objectType = sema.types.make(.classType(ClassType(
            classSymbol: symbol, args: [], nullability: .nonNull
        )))
        let globalID = arena.appendDecl(.global(KIRGlobal(symbol: symbol, type: objectType)))
        declIDs.append(globalID)

        declIDs.append(contentsOf: synthesizeObjectInitializer(
            objectDecl,
            objectSymbol: symbol,
            shared: shared
        ))
        return declIDs
    }


    private func emitSyntheticTopLevelExternalPropertyInitializers(
        arena: KIRArena,
        sema: SemaModule,
        interner: StringInterner,
        allTopLevelInitInstructions: inout KIRLoweringEmitContext
    ) {
        var existingGlobals: Set<SymbolID> = []
        for declaration in arena.declarations {
            guard case let .global(global) = declaration else { continue }
            existingGlobals.insert(global.symbol)
        }

        for symbolInfo in sema.symbols.allSymbols()
        where symbolInfo.kind == .property || symbolInfo.kind == .field || symbolInfo.kind == .backingField
        {
            let symbol = symbolInfo.id
            guard let externalLinkName = sema.symbols.externalLinkNameIfKnown(for: symbol),
                  !externalLinkName.isEmpty,
                  !existingGlobals.contains(symbol)
            else { continue }
            let parentKind = sema.symbols.parentSymbolIfKnown(for: symbol).flatMap {
                sema.symbols.symbol($0)?.kind
            }
            guard parentKind == nil || parentKind == .package || parentKind == .object,
                  sema.symbols.backingFieldSymbol(for: symbol) == nil,
                  !sema.symbols.hasExtensionPropertyReceiver(symbol),
                  (!sema.symbols.hasPendingImportedMetadata(for: symbol)
                      || sema.symbols.extensionPropertyReceiverType(for: symbol) == nil),
                  let propertyType = sema.symbols.propertyType(for: symbol)
            else {
                continue
            }

            _ = arena.appendDecl(.global(KIRGlobal(symbol: symbol, type: propertyType)))
            existingGlobals.insert(symbol)

            let result = arena.appendTemporary(type: propertyType
            )
            let storage = arena.appendExpr(
                .symbolRef(symbol),
                type: propertyType
            )

            let getterArguments = externalGlobalPropertyGetterArguments(
                for: symbol, sema: sema, arena: arena, into: &allTopLevelInitInstructions
            )
            allTopLevelInitInstructions.append(
                .call(callee: interner.intern(externalLinkName), arguments: getterArguments, result: result, canThrow: false)
            )
            allTopLevelInitInstructions.append(
                .copy(from: result, to: storage)
            )
        }
    }

    private func appendImportedLibraryInitializerCalls(
        arena: KIRArena,
        sema: SemaModule,
        interner: StringInterner,
        allTopLevelInitInstructions: inout KIRLoweringEmitContext
    ) {
        func appendInitializer(_ initializerSymbol: SymbolID?) {
            guard let initializerSymbol else { return }
            guard let externalLinkName = sema.symbols.externalLinkNameIfKnown(for: initializerSymbol),
                  !externalLinkName.isEmpty
            else {
                return
            }
            let result = arena.appendTemporary(type: sema.types.unitType)
            allTopLevelInitInstructions.append(
                .call(symbol: initializerSymbol, callee: interner.intern(externalLinkName), arguments: [], result: result, canThrow: false)
            )
        }

        let importedSymbols = sema.symbols.allSymbols().filter { $0.flags.contains(.importedLibrary) }
        let materializedOwnerFQNames = Set(importedSymbols.compactMap { symbol -> String? in
            guard symbol.kind == .object || symbol.kind == .class || symbol.kind == .interface
                || symbol.kind == .annotationClass || symbol.kind == .enumClass
            else { return nil }
            return symbol.fqName.map { interner.resolve($0) }.joined(separator: ".")
        })
        let indexedInitializerLinks = sema.symbols.eagerIndexedLibraryInitializerLinks(
            materializedOwnerFQNames: materializedOwnerFQNames
        )

        func appendInitializerLink(_ linkName: String) {
            guard !linkName.isEmpty else { return }
            let result = arena.appendTemporary(type: sema.types.unitType)
            allTopLevelInitInstructions.append(
                .call(callee: interner.intern(linkName), arguments: [], result: result, canThrow: false)
            )
        }

        // Imported top-level properties can capture an object singleton. Make
        // every imported object's eager handle (and its interface registrations)
        // available before enum or library property initialization. Keeping
        // these in one symbol-order pass let a library initializer run before
        // its object initializer, leaving interface-typed singleton properties
        // with a null receiver in the consuming module.
        for symbol in importedSymbols {
            guard sema.symbols.mayHaveImportedInitializers(for: symbol.id) else { continue }
            let forceDecode = sema.symbols.importedInitializerInfoIsIncomplete(for: symbol.id)
            switch symbol.kind {
            case .object:
                appendInitializer(
                    forceDecode
                        ? sema.symbols.objectInitializerSymbol(for: symbol.id)
                        : sema.symbols.objectInitializerSymbolIfKnown(for: symbol.id)
                )
            case .class, .interface, .annotationClass:
                appendInitializer(
                    forceDecode
                        ? sema.symbols.companionObjectInitializerSymbol(for: symbol.id)
                        : sema.symbols.companionObjectInitializerSymbolIfKnown(for: symbol.id)
                )
            case .enumClass:
                appendInitializer(
                    forceDecode
                        ? sema.symbols.companionObjectInitializerSymbol(for: symbol.id)
                        : sema.symbols.companionObjectInitializerSymbolIfKnown(for: symbol.id)
                )
            default:
                break
            }
        }
        for linkName in indexedInitializerLinks.beforeEnumEntries {
            appendInitializerLink(linkName)
        }

        // Enum entry initialization may itself access imported singletons, so
        // keep it after all object and companion handles have been allocated.
        for symbol in importedSymbols where symbol.kind == .enumClass {
            appendInitializer(
                sema.symbols.importedInitializerInfoIsIncomplete(for: symbol.id)
                    ? sema.symbols.enumStaticInitSymbol(for: symbol.id)
                    : sema.symbols.enumStaticInitSymbolIfKnown(for: symbol.id)
            )
        }
        for linkName in indexedInitializerLinks.enumStatic {
            appendInitializerLink(linkName)
        }

        // Run library stored-property initializers only after singleton handles
        // and enum entries have been prepared. Keep the existing imported-symbol
        // order among libraries' top-level initializer calls.
        for symbol in importedSymbols where symbol.kind == .function {
            guard interner.resolve(symbol.name).hasPrefix("__kk_library_top_level_init_") else { continue }
            appendInitializer(symbol.id)
        }
    }

    private func appendCompanionInitializerCalls(
        arena: KIRArena,
        sema: SemaModule,
        allTopLevelInitInstructions: inout KIRLoweringEmitContext
    ) {
        let companionInitializers = ctx.allCompanionInitializers()
        guard !companionInitializers.isEmpty else { return }
        for initializer in companionInitializers {
            let result = arena.appendTemporary(type: sema.types.unitType
            )
            allTopLevelInitInstructions.append(
                .call(symbol: initializer.symbol, callee: initializer.name, arguments: [], result: result, canThrow: false)
            )
        }
    }
}
