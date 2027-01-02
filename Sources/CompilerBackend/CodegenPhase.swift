import Foundation

import CompilerCore

public final class CodegenPhase: CompilerPhase {
    public static let name = "Codegen"

    static let targetKotlinLanguageVersion = (major: 2, minor: 4, patch: 20)

    private let session: LLVMBackendSession?

    public init() { session = nil }

    init(session: LLVMBackendSession) { self.session = session }

    public func run(_ ctx: CompilationContext) throws {
        guard CompilerOptions.isValidModuleName(ctx.options.moduleName) else {
            ctx.diagnostics.error("KSWIFTK-PIPELINE-0004", CompilerOptions.invalidModuleNameMessage, range: nil)
            throw CompilerPipelineError.invalidInput(CompilerOptions.invalidModuleNameMessage)
        }
        if let error = NativeLibraryPartitionConfiguration.validationError(ctx.options) {
            ctx.diagnostics.error("KSWIFTK-PIPELINE-0004", error, range: nil)
            throw CompilerPipelineError.invalidInput(error)
        }
        if ctx.options.emit.isJVM {
            try JVMCodegenPhase().run(ctx)
            return
        }
        guard let kir = ctx.kir else {
            throw CompilerPipelineError.invalidInput("KIR not available for codegen.")
        }
        let fileFacadeNamesByFileID = withSubPhaseTiming("fileFacades", timer: ctx.phaseTimer) {
            CodegenSymbolSupport.fileFacadeNames(from: ctx.ast)
        }
        func backend() throws -> LLVMBackend {
            try withSubPhaseTiming("init", timer: ctx.phaseTimer) {
                try makeBackend(ctx: ctx)
            }
        }
        let functionLinkInfo = withSubPhaseTiming("linkInfo", timer: ctx.phaseTimer) {
            makeFunctionLinkInfo(module: kir, ctx: ctx, fileFacadeNamesByFileID: fileFacadeNamesByFileID)
        }
        let reflectionRecords = withSubPhaseTiming("reflectionRecords", timer: ctx.phaseTimer) {
            buildReflectionMetadataRecords(ctx: ctx, functionLinkInfo: functionLinkInfo)
        }

        do {
            switch ctx.options.emit {
            case .llvmIR:
                let path = outputPath(base: ctx.options.outputPath, defaultExtension: "ll")
                try backend().emitLLVMIR(
                    module: kir,
                    outputIRPath: path,
                    interner: ctx.interner,
                    typeSystem: ctx.sema?.types,
                    symbols: ctx.sema?.symbols,
                    sourceManager: ctx.sourceManager,
                    fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                    reflectionMetadataRecords: reflectionRecords,
                    reflectionMetadataSymbolPrefix: ctx.options.moduleName
                )
                ctx.storeGeneratedLLVMIRPath(path)

            case .object:
                let path = outputPath(base: ctx.options.outputPath, defaultExtension: "o")
                try backend().emitObject(
                    module: kir,
                    outputObjectPath: path,
                    interner: ctx.interner,
                    typeSystem: ctx.sema?.types,
                    symbols: ctx.sema?.symbols,
                    sourceManager: ctx.sourceManager,
                    fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                    reflectionMetadataRecords: reflectionRecords,
                    reflectionMetadataSymbolPrefix: ctx.options.moduleName
                )
                ctx.storeGeneratedObjectPath(path)

            case .executable:
                if ctx.options.target.isWasm {
                    let path = outputPath(base: ctx.options.outputPath, defaultExtension: "wasm")
                    try emitWasmModule(module: kir, outputPath: path, ctx: ctx)
                    return
                }
                let path = executableObjectPath(base: ctx.options.outputPath)
                let objectPaths = try backend().emitExecutableObjects(
                    module: kir,
                    outputObjectPath: path,
                    outputObjectsDir: path + ".objects",
                    interner: ctx.interner,
                    typeSystem: ctx.sema?.types,
                    symbols: ctx.sema?.symbols,
                    sourceManager: ctx.sourceManager,
                    fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                    reflectionMetadataRecords: reflectionRecords,
                    reflectionMetadataSymbolPrefix: ctx.options.moduleName
                )
                ctx.storeGeneratedObjectPaths(objectPaths)

            case .library:
                try emitLibrary(
                    module: kir,
                    backend: ctx.options.target.isWasm ? nil : backend(),
                    ctx: ctx,
                    reflectionMetadataRecords: reflectionRecords,
                    reflectionMetadataSymbolPrefix: ctx.options.moduleName,
                    fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                    functionLinkInfo: functionLinkInfo
                )

            case .kirDump, .jvmClass, .jvmJar, .dex, .apk:
                return
            }
        } catch LLVMBackendError.bindingsUnavailable {
            throw LLVMBackendError.bindingsUnavailable
        } catch {
            if !ctx.diagnostics.hasError {
                ctx.diagnostics.error(
                    "KSWIFTK-PIPELINE-0004",
                    "Codegen phase could not emit requested output: \(error)",
                    range: nil
                )
            }
            throw CompilerPipelineError.outputUnavailable
        }
    }

    private func outputPath(base: String, defaultExtension: String) -> String {
        let fileURL = URL(fileURLWithPath: base)
        if fileURL.pathExtension.isEmpty {
            return fileURL.appendingPathExtension(defaultExtension).path
        }
        return base
    }

    private func emitWasmModule(module kir: KIRModule, outputPath: String, ctx: CompilationContext) throws {
        var entrySymbol: SymbolID?
        if let ast = ctx.ast, let sema = ctx.sema {
            entrySymbol = ExecutableEntryPointSelector.firstFileLevelSymbol(
                ast: ast,
                bindings: sema.bindings,
                arena: kir.arena,
                interner: ctx.interner,
                symbols: sema.symbols,
                entryPointFQName: ctx.options.entryPointFQName
            )
        }
        let result = try WasmEmitter().emitModule(
            module: kir,
            interner: ctx.interner,
            symbols: ctx.sema?.symbols,
            types: ctx.sema?.types,
            entrySymbol: entrySymbol,
            target: ctx.options.target,
            diagnostics: ctx.diagnostics,
            assertionsMode: ctx.options.assertionsMode,
            jsClocks: Set(ctx.options.runtimeFlags.compactMap(WasmJSClock.init(rawValue:))),
            jsRandomSeed: ctx.options.runtimeFlags.contains("wasm-js-random-seed")
        )
        guard result.directlyReachedStubs.isEmpty else {
            ctx.diagnostics.error(
                "KSWIFTK-WASM-0006",
                "Cannot emit a Wasm executable that directly calls unimplemented runtime callees: \(result.directlyReachedStubs.joined(separator: ", ")).",
                range: nil
            )
            throw CompilerPipelineError.outputUnavailable
        }
        try Data(result.bytes).write(to: URL(fileURLWithPath: outputPath), options: .atomic)
    }

    private func executableObjectPath(base: String) -> String {
        // Keep the linker output path and the intermediate object path distinct,
        // even when the user passes an executable filename with an extension.
        let fileURL = URL(fileURLWithPath: base)
        if fileURL.pathExtension == "o" {
            return fileURL
                .deletingPathExtension()
                .appendingPathExtension("executable")
                .appendingPathExtension("o")
                .path
        }
        return fileURL.appendingPathExtension("o").path
    }

    private func emitLibrary(
        module: KIRModule,
        backend: LLVMBackend?,
        ctx: CompilationContext,
        reflectionMetadataRecords: [MetadataRecord] = [],
        reflectionMetadataSymbolPrefix: String? = nil,
        fileFacadeNamesByFileID: [Int32: String] = [:],
        functionLinkInfo: FunctionLinkInfo = FunctionLinkInfo()
    ) throws {
        let fm = FileManager.default
        let outputDir = libraryOutputPath(base: ctx.options.outputPath)
        let objectsDir = outputDir + "/objects"
        let inlineDir = outputDir + "/inline-kir"

        if fm.fileExists(atPath: outputDir) {
            try fm.removeItem(atPath: outputDir)
        }
        try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: objectsDir, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: inlineDir, withIntermediateDirectories: true)

        // module as bitcode (~2x the object size) for LTO experiments. Opt-in
        // because no consumer reads it: measured on hello.kt, importing the
        // needed stdlib bitcode and re-running codegen costs ~6s versus 0.42s
        // for the current prebuilt-object link.
        let bitcodeRelativePath = "bitcode/\(ctx.options.moduleName)_0.bc"
        let bitcodePath: String?
        if ctx.options.stdlibOnly && ctx.options.frontendFlags.contains("stdlib-bitcode") {
            try fm.createDirectory(atPath: outputDir + "/bitcode", withIntermediateDirectories: true)
            bitcodePath = try NativeArtifactOutputPath.checked(
                moduleName: ctx.options.moduleName, relativePath: bitcodeRelativePath, under: outputDir
            )
        } else {
            bitcodePath = nil
        }
        let nativeTool = !ctx.options.target.isWasm
            && (backend.map { NativeObjectInventory.selectedTool(library: $0.bindings.libraryPath) != nil } ?? false)
        let providerABI = nativeTool && ctx.options.stdlibOnly ? NativeProviderABIRecorder() : nil
        let inlineReferences = nativeTool && !ctx.options.stdlibOnly && !ctx.options.effectiveLibrarySearchPaths.isEmpty
            ? NativeInlineReferences() : nil
        let relativeObjectPaths: [String]
        let runtimeCallbackRawSymbols: Set<SymbolID>?
        if let backend {
            let emission = try backend.emitLibraryObjects(
                module: module,
                outputObjectsDir: objectsDir,
                interner: ctx.interner,
                typeSystem: ctx.sema?.types,
                symbols: ctx.sema?.symbols,
                sourceManager: ctx.sourceManager,
                fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                reflectionMetadataRecords: reflectionMetadataRecords,
                reflectionMetadataSymbolPrefix: reflectionMetadataSymbolPrefix,
                linkOnceODRSymbols: Self.libraryLinkOnceODRSymbols(
                    stdlibOnly: ctx.options.stdlibOnly,
                    sourceManager: ctx.sourceManager,
                    symbols: ctx.sema?.symbols
                ),
                serialPartitions: NativeLibraryPartitionConfiguration.isEnabled(ctx.options),
                reportPartitionPlan: ctx.options.frontendFlags.contains("report-native-partition-plan"),
                bitcodeOutputPath: bitcodePath,
                providerABI: providerABI
            )
            relativeObjectPaths = emission.paths
            runtimeCallbackRawSymbols = emission.runtimeCallbackRawSymbols
            ctx.storeGeneratedObjectPath(outputDir + "/" + (relativeObjectPaths.first ?? "objects/\(ctx.options.moduleName)_0.o"))
        } else {
            // On wasm the artifact's .o is never linked (`LinkPhase` bypasses
            // native linking and `WasmEmitter` lowers directly from KIR), so
            // invoking LLVM to emit a wasm32 object file wastes gigabytes of
            // memory and several minutes for an unused binary.
            relativeObjectPaths = []
            runtimeCallbackRawSymbols = nil
        }

        try withSubPhaseTiming("inlineKIRArtifacts", timer: ctx.phaseTimer) {
            try emitInlineKIRArtifacts(
                module: module, outputDir: inlineDir, ctx: ctx, functionLinkInfo: functionLinkInfo,
                nativeReferences: inlineReferences
            )
        }

        let manifestPath = outputDir + "/manifest.json"
        let metadataPath = outputDir + "/metadata.bin"

        let targetString = "\(ctx.options.target.arch)-\(ctx.options.target.vendor)-\(ctx.options.target.os)"
        var manifestDict: [String: Any] = [
            "formatVersion": 2,
            "moduleName": ctx.options.moduleName,
            "kotlinLanguageVersion": "\(Self.targetKotlinLanguageVersion.major).\(Self.targetKotlinLanguageVersion.minor).\(Self.targetKotlinLanguageVersion.patch)",
            "compilerVersion": CompilerBuildInfo.version,
            "sourceVarargStorageABI": "array-v1",
            "target": targetString,
            "objects": relativeObjectPaths,
            "metadata": "metadata.bin",
            "inlineKIRDir": "inline-kir",
            "runtimeReflectionMetadataScope": ctx.options.includeNonPublicReflectionMetadata || ctx.options.stdlibOnly
                ? "all"
                : "public",
            "precomputedReflectionRecords": true
        ]
        let root = URL(fileURLWithPath: outputDir).resolvingSymlinksInPath().standardizedFileURL
        let objectPaths = relativeObjectPaths.map { root.appendingPathComponent($0).path }
        if ctx.options.stdlibOnly {
            manifestDict["libraryKind"] = "stdlib"
            if bitcodePath != nil {
                manifestDict["bitcode"] = [bitcodeRelativePath]
            }
            manifestDict["stdlibManifestHash"] = BundledStdlib.manifestHash(profile: ctx.options.stdlibProfile, forWasmTarget: ctx.options.target.isWasm)
            if ctx.options.stdlibProfile != .full {
                manifestDict["stdlibProfile"] = ctx.options.stdlibProfile.rawValue
            }
            manifestDict["bundledMemberIndex"] = "bundled-members.bin"
            manifestDict["precomputedSyntheticStubs"] = true
            if let backend, let abi = providerABI?.finish(paths: objectPaths, target: ctx.options.target, bindings: backend.bindings) {
                manifestDict["nativeStdlibABI"] = try abi.write(in: root)
            }
        } else if let backend, let inlineReferences, !objectPaths.isEmpty {
            let inputs = try LinkPhase().discoverLibraryLinkInputs(
                searchPaths: ctx.options.effectiveLibrarySearchPaths,
                target: ctx.options.target
            )
            let receipt = try inputs.dependencies.validate(
                emitted: objectPaths, inline: inlineReferences, ctx: ctx, bindings: backend.bindings
            )
            manifestDict["requiredNativeStdlibSymbols"] = receipt?.symbols
            manifestDict["nativeStdlibABI"] = try receipt?.abi?.write(in: root)
        }
        if let topLevelInitializer = module.arena.declarations.lazy.compactMap({ declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("__kk_library_top_level_init_")
            else { return nil }
            return function
        }).first,
           let linkName = functionLinkInfo.functionLinkNamesBySymbol[topLevelInitializer.symbol] {
            manifestDict["topLevelInitializerLinkName"] = linkName
        }
        let manifestData = try JSONSerialization.data(withJSONObject: manifestDict, options: [.sortedKeys, .prettyPrinted])
        var manifestString = String(data: manifestData, encoding: .utf8) ?? ""
        manifestString = manifestString.replacingOccurrences(of: "\" : \"", with: "\": \"")

        try withSubPhaseTiming("libraryMetadata", timer: ctx.phaseTimer) {
            let metadata = makeMetadata(
                ctx: ctx, module: module, functionLinkInfo: functionLinkInfo,
                runtimeCallbackRawSymbols: runtimeCallbackRawSymbols
            )
            if ctx.options.stdlibOnly, metadata.bundledMemberIndex == nil {
                throw CompilerPipelineError.invalidInput("Stdlib artifact requires Sema declaration metadata.")
            }
            try metadata.data.write(to: URL(fileURLWithPath: metadataPath), options: .atomic)
            if let bundledMemberIndex = metadata.bundledMemberIndex {
                try bundledMemberIndex.write(
                    to: URL(fileURLWithPath: outputDir + "/bundled-members.bin"),
                    options: .atomic
                )
            }
        }
        // The manifest is the publication boundary: a failed body or metadata
        // write leaves this newly created output directory undiscoverable as a
        // valid library. Publish it atomically only after every payload exists.
        try manifestString.write(to: URL(fileURLWithPath: manifestPath), atomically: true, encoding: .utf8)
    }

    // Bundled stdlib functions appear in every source-backed compilation unit.
    // Use linkonce_odr there so the linker can deduplicate them. The stdlib
    // artifact itself provides those symbols, so its definitions must remain
    // externally visible. Do not build the discarded set for that producer.
    static func libraryLinkOnceODRSymbols(
        stdlibOnly: Bool,
        sourceManager: SourceManager,
        symbols: SymbolTable?
    ) -> Set<SymbolID> {
        guard !stdlibOnly, let symbols else { return [] }
        let bundledFileIDs = Set(sourceManager.fileIDs()
            .filter { sourceManager.origin(of: $0)?.isBundledStdlib == true }
            .map(\.rawValue))
        return Set(symbols.allSymbols()
            .lazy
            .filter { sym in
                guard let declSite = sym.declSite else { return false }
                return bundledFileIDs.contains(declSite.start.file.rawValue)
            }
            .map(\.id))
    }

    private func makeBackend(ctx: CompilationContext) throws -> LLVMBackend {
        return try LLVMBackend(
            target: ctx.options.target,
            optLevel: ctx.options.optLevel,
            debugInfo: ctx.options.debugInfo,
            diagnostics: ctx.diagnostics,
            moduleName: ctx.options.moduleName,
            phaseTimer: ctx.phaseTimer,
            parallelJobs: ctx.options.codegenWorkers,
            maxInstructionsPerObjectPartition: ctx.options.codegenPartitionInstructions,
            profileLinuxLLVMProcessLock: ctx.options.frontendFlags.contains("time-llvm-lock"),
            session: session ?? LLVMBackendSession()
        )
    }

    struct FunctionLinkInfo {
        var functionLinkNamesBySymbol: [SymbolID: String] = [:]
        var inlineFunctionSymbols: Set<SymbolID> = []
        /// `isInlineOnly` declarations (e.g. lambdas carrying a non-local
        /// return) are never emitted into an object file, so their link name
        /// would be a dangling extern reference for a consumer of serialized
        /// inline KIR. Codegen resolves references to them to `zeroValue`.
        var unemittedFunctionSymbols: Set<SymbolID> = []
    }

    func makeFunctionLinkInfo(
        module: KIRModule,
        ctx: CompilationContext,
        fileFacadeNamesByFileID: [Int32: String]
    ) -> FunctionLinkInfo {
        var info = FunctionLinkInfo()
        guard let sema = ctx.sema else {
            return info
        }
        // Only library metadata needs these names. Runtime reflection uses
        // the inline set, and the native emitter declares its own symbols.
        // Preserve the early annotation lookups when imported metadata may load.
        let includeLibraryLinks = ctx.options.emit == .library
            || sema.symbols.hasLazySymbolMaterialization
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else {
                continue
            }
            if includeLibraryLinks {
                info.functionLinkNamesBySymbol[function.symbol] = CodegenSymbolSupport.cFunctionSymbol(
                    for: function,
                    interner: ctx.interner,
                    moduleName: ctx.options.moduleName,
                    symbols: sema.symbols,
                    fileFacadeNamesByFileID: fileFacadeNamesByFileID
                )
            }
            if function.isInline {
                info.inlineFunctionSymbols.insert(function.symbol)
            }
            if includeLibraryLinks && function.isInlineOnly {
                info.unemittedFunctionSymbols.insert(function.symbol)
            }
        }
        return info
    }

    // IDs belong to this emission's interner. Unlike String equality, the
    // interner preserves distinct UTF-16 spellings (and therefore UTF-8 bytes).
    // Bound the memo even when emitting a very large user or Wasm library.
    struct InlineCalleeEncodingCache {
        private let interner: StringInterner
        private var encodedByID: [InternedString: String] = [:]

        init(interner: StringInterner) {
            self.interner = interner
        }

        mutating func encode(_ callee: InternedString) -> String {
            if let encoded = encodedByID[callee] {
                return encoded
            }
            let encoded = Data(interner.resolve(callee).utf8).base64EncodedString()
            // An unknown ID resolves to the empty string; do not memoize it
            // in case the interner later assigns that ID.
            if !encoded.isEmpty, encodedByID.count < 4096 {
                encodedByID[callee] = encoded
            }
            return encoded
        }
    }

    private func emitInlineKIRArtifacts(
        module: KIRModule,
        outputDir: String,
        ctx: CompilationContext,
        functionLinkInfo: FunctionLinkInfo,
        nativeReferences: NativeInlineReferences?
    ) throws {
        guard let sema = ctx.sema else {
            return
        }
        let mangler = NameMangler()
        let functionLinkNamesBySymbol = functionLinkInfo.functionLinkNamesBySymbol
        var calleeEncodingCache = InlineCalleeEncodingCache(interner: ctx.interner)
        let isWasm = ctx.options.target.isWasm
        // Keep default and Wasm writes synchronous. Opt-in Native payload
        // batches retain canonical serial planning and at most two writers.
        var payloadWriter: InlineKIRPayloadWriter? = !isWasm
            && ctx.options.frontendJobs > 1
            && ctx.options.frontendFlags.contains("inline-kir-parallel-writes")
            ? InlineKIRPayloadWriter(directory: URL(fileURLWithPath: outputDir))
            : nil

        func writeKirbin(function: KIRFunction, mangled: String) throws {
            let fileName = MetadataEncoder.inlineKIRFileName(for: mangled)
            let filePath = outputDir + "/\(fileName)"
            let parameterSymbols = Set(function.params.map(\.symbol))
            let inlineBody = module.inlineArtifactBody(for: function)
            let referencedExpressions = Self.inlineReferencedExpressions(in: inlineBody)
            let serializer = InlineKIRSerializer(
                interner: ctx.interner,
                functionLinkNames: functionLinkNamesBySymbol,
                unemittedFunctionSymbols: functionLinkInfo.unemittedFunctionSymbols,
                parameterSymbols: parameterSymbols,
                symbols: sema.symbols,
                nativeReferences: nativeReferences
            )
            var content = ""
            var needsSeparator = false
            for instruction in inlineBody {
                if case let .constValue(result, .symbolRef(_)) = instruction,
                   !referencedExpressions.contains(result) {
                    continue
                }
                if needsSeparator { content.append("\n") }
                content.append(serializer.serialize(instruction, calleeEncodingCache: &calleeEncodingCache))
                needsSeparator = true
            }
            // Resolve the header after body serialization, preserving any lazy
            // symbol/interner work performed in the original instruction order.
            let paramSymbols = function.params.map { String($0.symbol.rawValue) }.joined(separator: ",")
            let header = """
            version=2
            nameB64=\(Self.base64Encode(ctx.interner.resolve(function.name)))
            params=\(function.params.count)
            paramSymbols=\(paramSymbols)
            suspend=\(function.isSuspend)
            body:
            """
            content.insert(contentsOf: header + "\n", at: content.startIndex)
            nativeReferences?.finishFile(fileName, path: filePath, content: content)
            // emitLibrary recreated this directory and has not published its
            // manifest. Each body need not create and rename a temporary file.
            if payloadWriter != nil {
                try payloadWriter?.append(name: fileName, content: content)
            } else {
                try content.write(to: URL(fileURLWithPath: filePath), atomically: false, encoding: .utf8)
            }
        }

        var initBodyFunctions: [KIRFunction] = []
        var standaloneBodyFunctions: [KIRFunction] = []
        var serializedSymbols: Set<SymbolID> = []
        for decl in module.arena.declarations {
            // Native artifacts only serialize inline functions. Do not resolve
            // a name for every other function in a full stdlib module.
            guard case let .function(function) = decl,
                  isWasm || function.isInline else {
                continue
            }
            let functionName = ctx.interner.resolve(function.name)
            let isInitBody = isWasm
                && Self.isLibraryInitBodyName(functionName)
            // On wasm the artifact's .o is never linked, so a non-inline
            // function's body must ship as serialized KIR keyed by its link
            // name; otherwise a declaration call from a consumer has no body
            // to materialize and `WasmEmitter` stubs it to `0`. Open,
            // abstract, and overriding members stay out: their vtable/itable
            // slots and direct calls resolve through wasm helper thunks that
            // a materialized body would displace.
            let isStandaloneBody = isWasm
                && !function.isInline
                && !function.isInlineOnly
                && !function.isSuspend
                && !function.body.isEmpty
                && (Self.isMaterializableWasmFunction(function.symbol, symbols: sema.symbols)
                    // Default-argument thunks use synthetic symbol IDs, not
                    // ordinary Sema function declarations. Their link names
                    // are recorded on the owning metadata declaration, and a
                    // Wasm consumer needs the actual body just as it does for
                    // a regular statically linked function.
                    || (function.symbol.rawValue < 0 && functionName.hasSuffix("$default")))
            guard function.isInline || isInitBody || isStandaloneBody else {
                continue
            }
            let mangled: String
            if isInitBody || isStandaloneBody,
               let linkName = functionLinkNamesBySymbol[function.symbol] {
                mangled = linkName
            } else if let symbol = sema.symbols.symbol(function.symbol) {
                mangled = mangler.mangle(
                    moduleName: ctx.options.moduleName, symbol: symbol,
                    symbols: sema.symbols, types: sema.types,
                    nameResolver: { ctx.interner.resolve($0) }
                )
            } else if functionName.hasSuffix("$default"),
                      let linkName = functionLinkNamesBySymbol[function.symbol] {
                mangled = linkName
            } else {
                continue
            }
            try writeKirbin(function: function, mangled: mangled)
            if isWasm {
                serializedSymbols.insert(function.symbol)
                if isInitBody {
                    initBodyFunctions.append(function)
                }
                if isStandaloneBody {
                    standaloneBodyFunctions.append(function)
                }
            }
        }

        try payloadWriter?.finish()

        // On wasm the artifact's .o is never linked, so functions that
        // init-family or standalone bodies call (object constructors, direct
        // super implementations, top-level `val` factories) must ship too or
        // their side effects silently drop at materialization. Serialize the
        // transitive closure keyed by the callee's deterministic link name.
        if isWasm {
            let functionsBySymbol = module.inlineArtifactFunctionsBySymbol()
            let functionValueFactories = WasmArchivedFunctionValueFactories(interner: ctx.interner)
            let registerItableMethod = ctx.interner.intern("kk_object_register_itable_method")
            var worklist = initBodyFunctions + standaloneBodyFunctions
            var visited: Set<SymbolID> = []
            while let function = worklist.popLast() {
                guard visited.insert(function.symbol).inserted else {
                    continue
                }
                let body = module.inlineArtifactBody(for: function)
                var itableAddresses: Set<KIRExprID> = []
                var closureBodyParameterCounts: [KIRExprID: Int] = [:]
                for case let .call(_, callee, arguments, _, _, _, _, _) in body {
                    if callee == registerItableMethod, arguments.count == 4 {
                        itableAddresses.insert(arguments[3])
                    } else if let closure = functionValueFactories.closureBody(callee: callee, arguments: arguments) {
                        closureBodyParameterCounts[closure.expression] = closure.parameterCount
                    }
                }
                for instruction in body {
                    let targetFunction: KIRFunction
                    if let call = Self.calledFunctionSymbol(instruction),
                       let calledFunction = functionsBySymbol[call.symbol],
                       Self.isTransitiveWasmBodyDependency(
                           call.symbol,
                           symbols: sema.symbols,
                           isDirectCall: call.isDirectCall
                       ) {
                        targetFunction = calledFunction
                    } else if case let .constValue(result, .symbolRef(symbol)) = instruction,
                              itableAddresses.contains(result), symbol.rawValue < 0,
                              let bridge = functionsBySymbol[symbol],
                              ctx.interner.resolve(bridge.name).hasPrefix("kk_itable_bridge_"),
                              !bridge.isSuspend, !functionLinkInfo.unemittedFunctionSymbols.contains(symbol) {
                        targetFunction = bridge
                    } else if case let .constValue(result, .symbolRef(symbol)) = instruction,
                              let expectedParameters = closureBodyParameterCounts[result],
                              let closure = functionsBySymbol[symbol],
                              closure.params.count == expectedParameters,
                              !closure.isSuspend,
                              !functionLinkInfo.unemittedFunctionSymbols.contains(symbol) {
                        // Boxing a function value leaves its actual body address
                        // in an argument, not in the compiler's direct call graph.
                        targetFunction = closure
                    } else {
                        continue
                    }
                    let target = targetFunction.symbol
                    if !serializedSymbols.contains(target),
                       let linkName = functionLinkNamesBySymbol[target]
                           ?? sema.symbols.externalLinkName(for: target),
                       !linkName.isEmpty
                    {
                        try writeKirbin(function: targetFunction, mangled: linkName)
                        serializedSymbols.insert(target)
                    }
                    worklist.append(targetFunction)
                }
            }
        }
    }

    /// A function is a member when its owner's FQ name is exactly its own FQ
    /// name minus the last segment and that owner is not a package. Top-level
    /// extension functions can carry the receiver type as their registered
    /// parent without being members of it, so the parent kind alone is not
    /// enough.
    private static func isTopLevelFunction(_ symbol: SymbolID, symbols: SymbolTable) -> Bool {
        guard let info = symbols.symbol(symbol), info.kind == .function else {
            return false
        }
        guard let parent = symbols.parentSymbolIfKnown(for: symbol),
              let parentInfo = symbols.symbol(parent),
              parentInfo.kind != .package
        else {
            return true
        }
        return !parentInfo.fqName.elementsEqual(info.fqName.dropLast())
    }

    // Direct calls, including super calls, are statically bound and can use
    // the ordinary receiver ABI. Virtual dispatch stays on the vtable/itable
    // helper surface so a materialized body cannot displace a member thunk.
    private static func isTransitiveWasmBodyDependency(
        _ symbol: SymbolID,
        symbols: SymbolTable,
        isDirectCall: Bool
    ) -> Bool {
        guard let info = symbols.symbol(symbol) else {
            return true
        }
        guard info.kind == .function else {
            return true
        }
        if isDirectCall {
            return !info.flags.contains(.memberExtension)
        }
        return isMaterializableWasmFunction(symbol, symbols: symbols)
    }

    // Open or overriding members still belong to the vtable/itable helper
    // surface. Member extensions are excluded as well: their two-receiver ABI
    // does not match the single receiver shape serialized for ordinary members.
    private static func isMaterializableWasmFunction(_ symbol: SymbolID, symbols: SymbolTable) -> Bool {
        guard let info = symbols.symbol(symbol), info.kind == .function else {
            return false
        }
        if isTopLevelFunction(symbol, symbols: symbols) {
            return true
        }
        guard !info.flags.contains(.overrideMember),
              !info.flags.contains(.openType),
              !info.flags.contains(.abstractType),
              !info.flags.contains(.memberExtension),
              let parent = symbols.parentSymbolIfKnown(for: symbol),
              let parentInfo = symbols.symbol(parent),
              parentInfo.kind != .interface
        else {
            return false
        }
        return true
    }

    private static func calledFunctionSymbol(
        _ instruction: KIRInstruction
    ) -> (symbol: SymbolID, isDirectCall: Bool)? {
        switch instruction {
        case let .call(symbol, _, _, _, _, _, _, _):
            guard let symbol else { return nil }
            return (symbol, true)
        case let .virtualCall(symbol, _, _, _, _, _, _, _):
            guard let symbol else { return nil }
            return (symbol, false)
        default:
            return nil
        }
    }

    private static let libraryInitBodyNamePrefixes = [
        "__object_init_", "__companion_init_", "__enum_static_init_",
        "__kk_library_top_level_init_", "__kk_synthetic_companion_init_",
        "__klib_object_init_", "__klib_object_lazy_init_",
        "__object_lazy_init_", "__companion_lazy_init_", "__ctor_reflect_init_",
    ]

    private static func isLibraryInitBodyName(_ name: String) -> Bool {
        libraryInitBodyNamePrefixes.contains { name.hasPrefix($0) }
    }


    // Collect directly into the set instead of creating an array of every
    // reference and the short temporary arrays for individual instructions.
    static func inlineReferencedExpressions(in body: [KIRInstruction]) -> Set<KIRExprID> {
        var references: Set<KIRExprID> = []
        for instruction in body {
            switch instruction {
            case let .jumpIfEqual(lhs, rhs, _), let .returnIfEqual(lhs, rhs), let .binary(_, lhs, rhs, _):
                references.insert(lhs)
                references.insert(rhs)
            case let .unary(_, operand, _), let .nullAssert(operand, _):
                references.insert(operand)
            case let .call(_, _, arguments, _, _, _, _, _):
                references.formUnion(arguments)
            case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
                references.insert(receiver)
                references.formUnion(arguments)
            case let .copy(from, to):
                references.insert(from)
                references.insert(to)
            case let .jumpIfNotNull(value, _), let .storeGlobal(value, _),
                 let .rethrow(value), let .returnValue(value), let .resumeNonLocalReturn(value):
                references.insert(value)
            case let .nonLocalReturn(value, _):
                if let value { references.insert(value) }
            case .nop, .beginBlock, .endBlock, .label, .jump, .constValue, .loadGlobal, .returnUnit,
                 .beginNonLocalReturnScope, .endNonLocalReturnScope, .beginFinallyCleanup, .endFinallyCleanup,
                 .beginFinallyGuard, .endFinallyGuard:
                break
            }
        }
        return references
    }

    private struct InlineKIRSerializer {
        let interner: StringInterner
        let functionLinkNames: [SymbolID: String]
        let unemittedFunctionSymbols: Set<SymbolID>
        let parameterSymbols: Set<SymbolID>
        let symbols: SymbolTable
        let nativeReferences: NativeInlineReferences?

        private func resolvedLinkName(for symbol: SymbolID) -> String? {
            functionLinkNames[symbol] ?? symbols.externalLinkName(for: symbol)
        }

        func serialize(
            _ instruction: KIRInstruction,
            calleeEncodingCache: inout InlineCalleeEncodingCache
        ) -> String {
            switch instruction {
            case .nop:
                return "nop"
            case .beginBlock:
                return "beginBlock"
            case .endBlock:
                return "endBlock"
            case let .label(id):
                return "label id=\(id)"
            case let .jump(target):
                return "jump target=\(target)"
            case let .jumpIfEqual(lhs, rhs, target):
                return "jumpIfEqual lhs=\(lhs.rawValue) rhs=\(rhs.rawValue) target=\(target)"
            case let .constValue(result, value):
                return "const result=\(result.rawValue) value=\(serializeInlineExprKind(value))"
            case let .binary(op, lhs, rhs, result):
                return "binary op=\(op.rawValue) lhs=\(lhs.rawValue) rhs=\(rhs.rawValue) result=\(result.rawValue)"
            case .returnUnit:
                return "returnUnit"
            case let .returnValue(value):
                return "returnValue value=\(value.rawValue)"
            case let .returnIfEqual(lhs, rhs):
                return "returnIfEqual lhs=\(lhs.rawValue) rhs=\(rhs.rawValue)"
            case let .unary(op, operand, result):
                return "unary op=\(op.rawValue) operand=\(operand.rawValue) result=\(result.rawValue)"
            case let .nullAssert(operand, result):
                return "nullAssert operand=\(operand.rawValue) result=\(result.rawValue)"
            case let .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType):
                let fields = serializeInlineCallFields(
                    symbol: symbol,
                    callee: callee,
                    arguments: arguments,
                    result: result,
                    thrownResult: thrownResult,
                    calleeEncodingCache: &calleeEncodingCache
                )
                let qualifiedSuperValue = qualifiedSuperType.map { String($0.rawValue) } ?? "_"
                return "call symbol=\(fields.symbolValue) calleeB64=\(fields.calleeName) args=[\(fields.args)]"
                    + " result=\(fields.resultValue) canThrow=\(canThrow ? 1 : 0)"
                    + " thrownResult=\(fields.thrownResultValue) isSuperCall=\(isSuperCall ? 1 : 0)"
                    + " qualifiedSuperType=\(qualifiedSuperValue)" + fields.linkField + fields.symbolFQNameField
            case let .virtualCall(symbol, callee, receiver, arguments, result, canThrow, thrownResult, dispatch):
                let fields = serializeInlineCallFields(
                    symbol: symbol,
                    callee: callee,
                    arguments: arguments,
                    result: result,
                    thrownResult: thrownResult,
                    isVirtual: true,
                    calleeEncodingCache: &calleeEncodingCache
                )
                let dispatchStr = switch dispatch {
                case let .vtable(slot):
                    "vtable:\(slot)"
                case let .itable(interfaceSlot, methodSlot):
                    "itable:\(interfaceSlot):\(methodSlot)"
                case let .itableDynamic(interfaceTypeID, methodSlot):
                    "itableDynamic:\(interfaceTypeID):\(methodSlot)"
                }
                return "virtualCall symbol=\(fields.symbolValue) calleeB64=\(fields.calleeName)"
                    + " receiver=\(receiver.rawValue) args=[\(fields.args)]"
                    + " result=\(fields.resultValue) canThrow=\(canThrow ? 1 : 0)"
                    + " thrownResult=\(fields.thrownResultValue) dispatch=\(dispatchStr)"
                    + fields.linkField + fields.symbolFQNameField
            case let .jumpIfNotNull(value, target):
                return "jumpIfNotNull value=\(value.rawValue) target=\(target)"
            case let .copy(from, to):
                return "copy from=\(from.rawValue) to=\(to.rawValue)"
            case let .storeGlobal(value, symbol):
                collectGlobalReference(symbol)
                return "storeGlobal value=\(value.rawValue) symbol=\(symbol.rawValue)"
                    + inlineSymbolFQNameField(symbol)
            case let .loadGlobal(result, symbol):
                collectGlobalReference(symbol)
                return "loadGlobal result=\(result.rawValue) symbol=\(symbol.rawValue)"
                    + inlineSymbolFQNameField(symbol)
            case let .rethrow(value):
                return "rethrow value=\(value.rawValue)"
            case let .nonLocalReturn(value, target):
                let targetField = target.flatMap {
                    inlineReturnTargetLink($0)
                }.map { " targetB64=\(CodegenPhase.base64Encode($0))" } ?? ""
                if let value {
                    return "nonLocalReturn value=\(value.rawValue)" + targetField
                } else {
                    return "nonLocalReturnUnit" + targetField
                }
            case .beginFinallyGuard:
                return "beginFinallyGuard"
            case let .beginNonLocalReturnScope(value, target, function):
                let functionField = function.flatMap {
                    inlineReturnTargetLink($0)
                }.map { " functionB64=\(CodegenPhase.base64Encode($0))" } ?? ""
                return "beginNonLocalReturnScope value=\(value.rawValue) target=\(target)" + functionField
            case .endNonLocalReturnScope:
                return "endNonLocalReturnScope"
            case let .resumeNonLocalReturn(value):
                return "resumeNonLocalReturn value=\(value.rawValue)"
            case let .beginFinallyCleanup(skipping):
                return "beginFinallyCleanup skipping=\(skipping)"
            case .endFinallyCleanup:
                return "endFinallyCleanup"
            case .endFinallyGuard:
                return "endFinallyGuard"
            }
        }

        private func serializeInlineCallFields(
            symbol: SymbolID?,
            callee: InternedString,
            arguments: [KIRExprID],
            result: KIRExprID?,
            thrownResult: KIRExprID?,
            isVirtual: Bool = false,
            calleeEncodingCache: inout InlineCalleeEncodingCache
        ) -> (args: String, symbolValue: String, resultValue: String, thrownResultValue: String, calleeName: String, linkField: String, symbolFQNameField: String) {
            let linkName = symbol.flatMap { resolvedLinkName(for: $0) } ?? ""
            if !isVirtual, !linkName.isEmpty || symbol == nil {
                nativeReferences?.collect(linkName.isEmpty ? interner.resolve(callee) : linkName)
            }
            let linkField = linkName.isEmpty ? "" : " linkB64=\(CodegenPhase.base64Encode(linkName))"
            return (
                args: arguments.map { String($0.rawValue) }.joined(separator: ","),
                symbolValue: symbol.map { String($0.rawValue) } ?? "_",
                resultValue: result.map { String($0.rawValue) } ?? "_",
                thrownResultValue: thrownResult.map { String($0.rawValue) } ?? "_",
                calleeName: calleeEncodingCache.encode(callee),
                linkField: linkField,
                symbolFQNameField: inlineSymbolFQNameField(symbol)
            )
        }

        private func inlineSymbolFQNameField(_ symbol: SymbolID?) -> String {
            symbol.flatMap { inlineSymbolFQName($0) }
                .map { " symbolFQNameB64=\(CodegenPhase.base64Encode($0))" } ?? ""
        }

        private func inlineReturnTargetLink(_ target: KIRReturnTarget) -> String? {
            switch target {
            case let .function(symbol):
                resolvedLinkName(for: symbol)
            case let .importedFunction(link):
                interner.resolve(link)
            }
        }

        private func collectGlobalReference(_ symbol: SymbolID) {
            guard let nativeReferences,
                  let name = NativeEmitter.requiredImportedSlotName(for: symbol, symbols: symbols, interner: interner)
            else { return }
            nativeReferences.collect(name)
        }

        private func serializedSymbol(_ symbol: SymbolID, fQName: String) -> String {
            collectGlobalReference(symbol)
            return "symbolFQNameB64:\(CodegenPhase.base64Encode(fQName))"
        }

        private func serializedExternal(_ name: String) -> String {
            nativeReferences?.collect(name)
            return "externB64:\(CodegenPhase.base64Encode(name))"
        }

        private func serializeInlineExprKind(_ value: KIRExprKind) -> String {
            switch value {
            case let .intLiteral(intValue):
                "int:\(intValue)"
            case let .longLiteral(longValue):
                "long:\(longValue)"
            case let .uintLiteral(uintValue):
                "uint:\(uintValue)"
            case let .ulongLiteral(ulongValue):
                "ulong:\(ulongValue)"
            case let .floatLiteral(floatValue):
                "float:\(floatValue)"
            case let .doubleLiteral(doubleValue):
                "double:\(doubleValue)"
            case let .charLiteral(charValue):
                "char:\(charValue)"
            case let .boolLiteral(boolValue):
                "bool:\(boolValue ? 1 : 0)"
            case let .stringLiteral(text):
                "stringB64:\(CodegenPhase.base64Encode(interner.resolve(text)))"
            case let .symbolRef(symbol):
                if parameterSymbols.contains(symbol) {
                    "symbol:\(symbol.rawValue)"
                } else if unemittedFunctionSymbols.contains(symbol) {
                    // Bodies of `isInlineOnly` functions never reach an object
                    // file, so the link name would dangle in the consumer. Match
                    // codegen, which resolves the same `.symbolRef` to zero.
                    "temp:0"
                } else if let linkName = resolvedLinkName(for: symbol), !linkName.isEmpty {
                    serializedExternal(linkName)
                } else if let fQName = inlineSymbolFQName(symbol) {
                    serializedSymbol(symbol, fQName: fQName)
                } else {
                    "symbol:\(symbol.rawValue)"
                }
            case let .externSymbolAddress(name):
                serializedExternal(interner.resolve(name))
            case let .temporary(raw):
                "temp:\(raw)"
            case .null:
                "null"
            case .unit:
                "unit"
            }
        }

        private func inlineSymbolFQName(_ symbol: SymbolID) -> String? {
            // Imported inline KIR is consumed by a different symbol table, so raw
            // positive IDs are not stable across library boundaries.
            guard let semanticSymbol = symbols.symbol(symbol),
                  !semanticSymbol.fqName.isEmpty
            else {
                return nil
            }
            return semanticSymbol.fqName.map { interner.resolve($0) }.joined(separator: ".")
        }
    }

    private static func base64Encode(_ value: String) -> String {
        Data(value.utf8).base64EncodedString()
    }

    private func libraryOutputPath(base: String) -> String {
        if base.hasSuffix(".kklib") {
            return base
        }
        return base + ".kklib"
    }

    private func makeMetadata(
        ctx: CompilationContext,
        module: KIRModule,
        functionLinkInfo: FunctionLinkInfo,
        runtimeCallbackRawSymbols: Set<SymbolID>?
    ) -> (data: Data, bundledMemberIndex: Data?) {
        guard let sema = ctx.sema else {
            return (MetadataEncoder().serializeCompactIndexed([]), nil)
        }
        let functionLinkNamesBySymbol = functionLinkInfo.functionLinkNamesBySymbol
        let inlineFunctionSymbols = functionLinkInfo.inlineFunctionSymbols
        let bundledFileIDs = Set(ctx.sourceManager.fileIDs()
            .filter { ctx.sourceManager.origin(of: $0)?.isBundledStdlib == true }
            .map(\.rawValue))

        let excludeSourceFileIDs = ctx.options.stdlibOnly ? [] : bundledFileIDs

        let runtimeCallbackRawReturnSymbolIDs = NativeEmitter.collectRuntimeCallbackRawStringReturnSymbols(
            module: module,
            interner: ctx.interner,
            typeSystem: ctx.sema?.types,
            symbols: ctx.sema?.symbols,
            libraryRawSymbols: sema.symbols.hasLazySymbolMaterialization ? nil : runtimeCallbackRawSymbols,
            phaseTimer: ctx.phaseTimer
        )
        var objectInitializerLinkNames: [SymbolID: String] = [:]
        var companionInitializerLinkNames: [SymbolID: String] = [:]
        var objectLazyInitializerLinkNames: [SymbolID: String] = [:]
        var enumStaticInitLinkNames: [SymbolID: String] = [:]
        var emittedSourceBodySymbols: Set<SymbolID> = []
        for decl in module.arena.declarations {
            guard case let .function(function) = decl,
                  let linkName = functionLinkNamesBySymbol[function.symbol]
            else {
                continue
            }
            if !function.isInlineOnly, !function.body.isEmpty {
                emittedSourceBodySymbols.insert(function.symbol)
            }
            let functionName = ctx.interner.resolve(function.name)
            if let ownerID = Self.objectInitializerOwnerSymbolID(from: functionName) {
                objectInitializerLinkNames[SymbolID(rawValue: ownerID)] = linkName
            } else if let ownerID = Self.companionInitializerOwnerSymbolID(from: functionName) {
                companionInitializerLinkNames[SymbolID(rawValue: ownerID)] = linkName
            } else if let objectID = Self.objectLazyInitializerOwnerSymbolID(from: functionName) {
                objectLazyInitializerLinkNames[SymbolID(rawValue: objectID)] = linkName
            } else if let ownerID = Self.enumStaticInitOwnerSymbolID(
                from: functionName,
                symbol: function.symbol,
                sema: sema
            ) {
                enumStaticInitLinkNames[ownerID] = linkName
            }
        }

        let encoder = MetadataEncoder()
        let additionalWasmBodies: Set<SymbolID>
        if ctx.options.target.isWasm && !ctx.options.stdlibOnly {
            let initializerLinks = [objectInitializerLinkNames, companionInitializerLinkNames,
                                    objectLazyInitializerLinkNames, enumStaticInitLinkNames]
            let exportedInitializerLinks = Set(initializerLinks.flatMap { links in
                links.compactMap { owner, link in
                    Self.isExportedWasmMetadataOwner(owner, symbols: sema.symbols) ? link : nil
                }
            })
            additionalWasmBodies = Self.reachableWasmMetadataBodies(
                module: module, sema: sema, interner: ctx.interner,
                functionLinkNames: functionLinkNamesBySymbol, initializerLinks: exportedInitializerLinks
            )
        } else {
            additionalWasmBodies = []
        }
        let requiredNonPublicSymbols = ctx.options.stdlibOnly ? []
            : InlineMetadataDependencies.collect(
                module: module, sema: sema, additionalBodySymbols: additionalWasmBodies
            )
        let records = encoder.buildRecords(
            symbols: sema.symbols,
            types: sema.types,
            moduleName: ctx.options.moduleName,
            interner: ctx.interner,
            functionLinkNames: functionLinkNamesBySymbol,
            inlineFunctionSymbols: inlineFunctionSymbols,
            callableBodyOrigins: MetadataEncoder.callableBodyOrigins(
                ast: ctx.ast, sema: sema, emittedFunctions: emittedSourceBodySymbols,
                includeSyntheticStubs: ctx.options.stdlibOnly
            ),
            includeGeneratedEnumHelperBodyOrigins: !ctx.options.stdlibOnly,
            includeNonPublic: ctx.options.stdlibOnly,
            requiredNonPublicSymbols: requiredNonPublicSymbols,
            includeSynthetic: false,
            includeSyntheticNominalAnchors: ctx.options.stdlibOnly,
            includePrecomputedStdlibSynthesis: ctx.options.stdlibOnly,
            serializationClasses: sema.serializationClasses,
            excludeSourceFileIDs: excludeSourceFileIDs,
            runtimeCallbackRawReturnSymbolIDs: runtimeCallbackRawReturnSymbolIDs,
            objectInitializerLinkNames: objectInitializerLinkNames,
            companionInitializerLinkNames: companionInitializerLinkNames,
            objectLazyInitializerLinkNames: objectLazyInitializerLinkNames,
            enumStaticInitLinkNames: enumStaticInitLinkNames
        )
        let memberIndex = ctx.options.stdlibOnly
            ? BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: ctx.interner)
            : nil
        return (encoder.serializeCompactIndexed(records), memberIndex)
    }
    private func buildReflectionMetadataRecords(
        ctx: CompilationContext,
        functionLinkInfo: FunctionLinkInfo
    ) -> [MetadataRecord] {
        guard let sema = ctx.sema else {
            return []
        }
        let encoder = MetadataEncoder()
        return encoder.buildRecords(
            symbols: sema.symbols,
            types: sema.types,
            moduleName: ctx.options.moduleName,
            interner: ctx.interner,
            functionLinkNames: functionLinkInfo.functionLinkNamesBySymbol,
            inlineFunctionSymbols: functionLinkInfo.inlineFunctionSymbols,
            includeNonPublic: ctx.options.includeNonPublicReflectionMetadata || ctx.options.stdlibOnly,
            runtimeReflectionOnly: true
        )
    }

    /// Library consumers need FQN metadata for private globals and types
    /// reached by serialized Wasm bodies, not a public declaration for them.
    /// Start at exported statically linked functions and exported owners'
    /// initializer bodies, then use the same direct/virtual dependency rule
    /// as the KIR artifact writer. Unreachable private helpers stay private
    /// and are not added to metadata merely because they have a body.
    private static func reachableWasmMetadataBodies(
        module: KIRModule,
        sema: SemaModule,
        interner: StringInterner,
        functionLinkNames: [SymbolID: String],
        initializerLinks: Set<String>
    ) -> Set<SymbolID> {
        let functions = module.inlineArtifactFunctionsBySymbol()
        var worklist = functions.values.filter { function in
            let name = interner.resolve(function.name)
            if let link = functionLinkNames[function.symbol], initializerLinks.contains(link) {
                return true
            }
            if name.hasPrefix("__kk_library_top_level_init_") {
                return true
            }
            return !function.isInlineOnly && !function.isSuspend && !function.body.isEmpty
                && isExportedWasmMetadataOwner(function.symbol, symbols: sema.symbols)
                && isMaterializableWasmFunction(function.symbol, symbols: sema.symbols)
        }
        var visited: Set<SymbolID> = []
        while let function = worklist.popLast() {
            guard visited.insert(function.symbol).inserted else { continue }
            let body = module.inlineArtifactBody(for: function)
            for instruction in body {
                guard let call = calledFunctionSymbol(instruction),
                      let callee = functions[call.symbol],
                      isTransitiveWasmBodyDependency(call.symbol, symbols: sema.symbols,
                                                     isDirectCall: call.isDirectCall)
                else { continue }
                worklist.append(callee)
            }
        }
        return visited
    }

    private static func isExportedWasmMetadataOwner(_ symbol: SymbolID, symbols: SymbolTable) -> Bool {
        var current = symbol
        var visited: Set<SymbolID> = []
        while visited.insert(current).inserted, let info = symbols.symbol(current) {
            if info.kind == .package { return true }
            guard info.visibility == .public || info.visibility == .protected,
                  !info.flags.contains(.importedLibrary),
                  !info.flags.contains(.localFunction)
            else { return false }
            guard let parent = symbols.parentSymbolIfKnown(for: current) else { return true }
            current = parent
        }
        return false
    }

    private static func objectInitializerOwnerSymbolID(from name: String) -> Int32? {
        let prefix = "__object_init_"
        guard name.hasPrefix(prefix) else { return nil }
        let suffix = String(name.dropFirst(prefix.count))
        let parts = suffix.split(separator: "_").map(String.init)
        guard let first = parts.first else { return nil }
        return Int32(first)
    }

    private static func companionInitializerOwnerSymbolID(from name: String) -> Int32? {
        let prefix = "__companion_init_"
        guard name.hasPrefix(prefix) else { return nil }
        let suffix = String(name.dropFirst(prefix.count))
        let parts = suffix.split(separator: "_").map(String.init)
        guard parts.count >= 2, let ownerID = parts.first else { return nil }
        return Int32(ownerID)
    }

    private static func objectLazyInitializerOwnerSymbolID(from name: String) -> Int32? {
        for prefix in ["__object_lazy_init_", "__companion_lazy_init_"] where name.hasPrefix(prefix) {
            return Int32(name.dropFirst(prefix.count))
        }
        return nil
    }
    private static func enumStaticInitOwnerSymbolID(
        from name: String,
        symbol: SymbolID,
        sema: SemaModule
    ) -> SymbolID? {
        let prefix = "__enum_static_init_"
        guard name.hasPrefix(prefix) else { return nil }
        guard let functionSymbol = sema.symbols.symbol(symbol),
              functionSymbol.fqName.count >= 2
        else {
            return nil
        }
        let ownerFQName = Array(functionSymbol.fqName.dropLast())
        guard let ownerSymbol = sema.symbols.lookup(fqName: ownerFQName),
              sema.symbols.symbol(ownerSymbol)?.kind == .enumClass
        else {
            return nil
        }
        return ownerSymbol
    }
}
