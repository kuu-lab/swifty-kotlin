
import CompilerCore
import Foundation

/// Native object-emission-only options live in the Backend policy rather than
/// the core options API. CLI and direct Codegen share the same validation.
package enum NativeLibraryPartitionConfiguration {
    /// Opt-in object partitioning without concurrent emission, independent of
    /// frontend jobs. The instruction budget is an estimate, not a memory cap.
    package static func isEnabled(_ options: CompilerOptions) -> Bool {
        options.frontendFlags.contains("codegen-serial-partitions")
    }

    package static func validationError(_ options: CompilerOptions) -> String? {
        guard isEnabled(options) else { return nil }
        let flag = "codegen-serial-partitions"
        if options.emit != .library || options.target.isWasm {
            return "\(flag) requires Native --emit library"
        }
        if options.debugInfo {
            return "\(flag) cannot be combined with -g"
        }
        if options.frontendFlags.contains("stdlib-bitcode") {
            return "\(flag) cannot be combined with stdlib-bitcode"
        }
        if options.frontendFlags.contains("codegen-parallel") || options.frontendFlags.contains(where: { $0.hasPrefix("codegen-jobs=") }) {
            return "\(flag) cannot be combined with codegen-parallel or codegen-jobs"
        }
        let budgetPrefix = "codegen-partition-instructions="
        for budget in options.frontendFlags where budget.hasPrefix(budgetPrefix) {
            guard let value = Int(budget.dropFirst(budgetPrefix.count)), value > 0 else {
                return "\(flag) requires a positive codegen-partition-instructions budget"
            }
        }
        return nil
    }
}

/// Validate generated artifact paths at their write boundary, including existing symlinks.
enum NativeArtifactOutputPath {
    static func checked(moduleName: String, relativePath: String, under outputDir: String) throws -> String {
        guard CompilerOptions.isValidModuleName(moduleName) else {
            throw LLVMBackendError.nativeEmissionFailed(CompilerOptions.invalidModuleNameMessage)
        }
        let candidate = outputDir + "/" + relativePath
        guard !relativePath.isEmpty, !candidate.utf8.contains(0),
              let canonicalRoot = existingPath(outputDir),
              let canonicalCandidate = canonicalOutputPath(candidate),
              canonicalCandidate != canonicalRoot,
              canonicalCandidate.hasPrefix(canonicalRoot == "/" ? "/" : canonicalRoot + "/")
        else {
            throw LLVMBackendError.nativeEmissionFailed("Generated artifact path is outside its output directory.")
        }
        // Keep existing relative/absolute output spelling; the canonical path is only a boundary check.
        return candidate
    }

    private static func existingPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func canonicalOutputPath(_ path: String) -> String? {
        var info = stat()
        if lstat(path, &info) == 0 {
            // An existing leaf (including a symlink) must resolve successfully.
            return existingPath(path)
        }
        guard errno == ENOENT else { return nil }

        // The generated leaf need not exist yet, but its parent directory is
        // created before emission. Resolve that existing parent first: on macOS
        // Foundation gives different spellings to existing /private/tmp paths
        // and their nonexistent children. realpath also resolves symlinked parents.
        let url = URL(fileURLWithPath: path)
        guard let parent = existingPath(url.deletingLastPathComponent().path) else { return nil }
        return (parent == "/" ? parent : parent + "/") + url.lastPathComponent
    }
}

final class LLVMBackend {
    let target: TargetTriple
    private let moduleName: String
    private let optLevel: OptimizationLevel
    private let debugInfo: Bool
    let diagnostics: DiagnosticEngine
    let bindings: LLVMCAPIBindings
    private let reusableContext: LLVMCAPIBindings.LLVMContextRef?
    private let phaseTimer: PhaseTimer?
    private let parallelJobs: Int
    private let maxInstructionsPerObjectPartition: Int
    private let profileLinuxLLVMProcessLock: Bool

    init(
        target: TargetTriple,
        optLevel: OptimizationLevel,
        debugInfo: Bool,
        diagnostics: DiagnosticEngine,
        moduleName: String = "main",
        phaseTimer: PhaseTimer? = nil,
        parallelJobs: Int = 1,
        maxInstructionsPerObjectPartition: Int = CompilerOptions.defaultCodegenPartitionInstructions,
        profileLinuxLLVMProcessLock: Bool = false,
        session: LLVMBackendSession = LLVMBackendSession()
    ) throws {
        self.target = target
        self.moduleName = moduleName
        self.phaseTimer = phaseTimer
        self.parallelJobs = parallelJobs
        self.maxInstructionsPerObjectPartition = maxInstructionsPerObjectPartition
        self.profileLinuxLLVMProcessLock = profileLinuxLLVMProcessLock
        self.optLevel = optLevel
        self.debugInfo = debugInfo
        self.diagnostics = diagnostics

        guard let bindings = session.loadBindings() else {
            diagnostics.error(
                "KSWIFTK-BACKEND-1007",
                "LLVM backend is unavailable because the LLVM C API bindings could not be loaded.",
                range: nil
            )
            throw LLVMBackendError.bindingsUnavailable
        }
        self.bindings = bindings
        self.reusableContext = session.reusableContext(for: bindings)
    }

    func emitObject(
        module: KIRModule,
        outputObjectPath: String,
        interner: StringInterner,
        typeSystem: TypeSystem? = nil,
        symbols: SymbolTable? = nil,
        sourceManager: SourceManager? = nil,
        fileFacadeNamesByFileID: [Int32: String] = [:],
        reflectionMetadataRecords: [MetadataRecord] = [],
        reflectionMetadataSymbolPrefix: String? = nil,
        linkOnceODRSymbols: Set<SymbolID> = [],
        bitcodeOutputPath: String? = nil
    ) throws {
        try emitNative(
            context: "object",
            nativeEmit: { bindings in
                let emitter = withSubPhaseTiming("initEmitter", timer: phaseTimer) {
                    makeEmitter(
                        bindings: bindings,
                        module: module,
                        interner: interner,
                        typeSystem: typeSystem,
                        symbols: symbols,
                        sourceManager: sourceManager,
                        fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                        reflectionMetadataRecords: reflectionMetadataRecords,
                        reflectionMetadataSymbolPrefix: reflectionMetadataSymbolPrefix,
                        linkOnceODRSymbols: linkOnceODRSymbols,
                        maxInstructionsPerObjectPartition: maxInstructionsPerObjectPartition,
                        profileLinuxLLVMProcessLock: profileLinuxLLVMProcessLock
                    )
                }
                try emitter.emitObject(outputPath: outputObjectPath, bitcodeOutputPath: bitcodeOutputPath)
            }
        )
    }

    func emitExecutableObjects(
        module: KIRModule,
        outputObjectPath: String,
        outputObjectsDir: String,
        interner: StringInterner,
        typeSystem: TypeSystem? = nil,
        symbols: SymbolTable? = nil,
        sourceManager: SourceManager? = nil,
        fileFacadeNamesByFileID: [Int32: String] = [:],
        reflectionMetadataRecords: [MetadataRecord] = [],
        reflectionMetadataSymbolPrefix: String? = nil,
        linkOnceODRSymbols: Set<SymbolID> = []
    ) throws -> [String] {
        guard parallelJobs > 1, !debugInfo else {
            try emitObject(
                module: module,
                outputObjectPath: outputObjectPath,
                interner: interner,
                typeSystem: typeSystem,
                symbols: symbols,
                sourceManager: sourceManager,
                fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                reflectionMetadataRecords: reflectionMetadataRecords,
                reflectionMetadataSymbolPrefix: reflectionMetadataSymbolPrefix,
                linkOnceODRSymbols: linkOnceODRSymbols
            )
            return [outputObjectPath]
        }
        try FileManager.default.createDirectory(atPath: outputObjectsDir, withIntermediateDirectories: true)
        let relativePaths: [String] = try emitNative(
            context: "partitioned executable objects",
            nativeEmit: { bindings in
                let emitter = withSubPhaseTiming("initEmitter", timer: phaseTimer) {
                    makeEmitter(
                        bindings: bindings,
                        module: module,
                        interner: interner,
                        typeSystem: typeSystem,
                        symbols: symbols,
                        sourceManager: sourceManager,
                        fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                        reflectionMetadataRecords: reflectionMetadataRecords,
                        reflectionMetadataSymbolPrefix: reflectionMetadataSymbolPrefix,
                        linkOnceODRSymbols: linkOnceODRSymbols,
                        maxInstructionsPerObjectPartition: maxInstructionsPerObjectPartition,
                        profileLinuxLLVMProcessLock: profileLinuxLLVMProcessLock
                    )
                }
                return try emitter.emitPartitionedObjects(
                    outputObjectsDir: outputObjectsDir,
                    moduleName: moduleName
                )
            }
        )
        return relativePaths.map { outputObjectsDir + "/" + ($0 as NSString).lastPathComponent }
    }

    func emitLibraryObjects(
        module: KIRModule,
        outputObjectsDir: String,
        interner: StringInterner,
        typeSystem: TypeSystem? = nil,
        symbols: SymbolTable? = nil,
        sourceManager: SourceManager? = nil,
        fileFacadeNamesByFileID: [Int32: String] = [:],
        reflectionMetadataRecords: [MetadataRecord] = [],
        reflectionMetadataSymbolPrefix: String? = nil,
        linkOnceODRSymbols: Set<SymbolID> = [],
        serialPartitions: Bool = false,
        reportPartitionPlan: Bool = false,
        bitcodeOutputPath: String? = nil,
        providerABI: NativeProviderABIRecorder? = nil
    ) throws -> (paths: [String], runtimeCallbackRawSymbols: Set<SymbolID>?) {
        guard CompilerOptions.isValidModuleName(moduleName) else {
            throw LLVMBackendError.nativeEmissionFailed(CompilerOptions.invalidModuleNameMessage)
        }
        return try emitNative(
            context: "library objects",
            nativeEmit: { bindings in
                let emitter = withSubPhaseTiming("initEmitter", timer: phaseTimer) {
                    makeEmitter(
                        bindings: bindings,
                        module: module,
                        interner: interner,
                        typeSystem: typeSystem,
                        symbols: symbols,
                        sourceManager: sourceManager,
                        fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                        reflectionMetadataRecords: reflectionMetadataRecords,
                        reflectionMetadataSymbolPrefix: reflectionMetadataSymbolPrefix,
                        linkOnceODRSymbols: linkOnceODRSymbols,
                        maxInstructionsPerObjectPartition: maxInstructionsPerObjectPartition,
                        profileLinuxLLVMProcessLock: profileLinuxLLVMProcessLock
                    )
                }
                if serialPartitions, bitcodeOutputPath != nil {
                    throw LLVMBackendError.nativeEmissionFailed("serial library partitions do not support bitcode")
                }
                // Only the actual library emission reports a reusable fact;
                // an ineligible partition fallback reports its later serial selection.
                var runtimeCallbackRawSymbols: Set<SymbolID>?
                let reportLibraryRawSymbols: (Set<SymbolID>?) -> Void = { runtimeCallbackRawSymbols = $0 }
                let paths: [String]
                if (serialPartitions || parallelJobs > 1), bitcodeOutputPath == nil {
                    paths = try emitter.emitPartitionedObjects(
                        outputObjectsDir: outputObjectsDir,
                        moduleName: moduleName,
                        serial: serialPartitions,
                        reportPlan: reportPartitionPlan,
                        reportLibraryRawSymbols: reportLibraryRawSymbols,
                        providerABI: providerABI
                    )
                } else {
                    if reportPartitionPlan {
                        NativeObjectPartitionPlanReceipt.write(NativeObjectPartitionPlanReceipt.unavailableLine(
                            target: emitter.targetTripleString(), opt: optLevel.rawValue,
                            reason: bitcodeOutputPath == nil ? "worker-count" : "bitcode"
                        ))
                    }
                    let objectPath = try NativeArtifactOutputPath.checked(
                        moduleName: moduleName, relativePath: "\(moduleName)_0.o", under: outputObjectsDir
                    )
                    try emitter.emitObject(
                        outputPath: objectPath, bitcodeOutputPath: bitcodeOutputPath,
                        reportLibraryRawSymbols: reportLibraryRawSymbols, providerABI: providerABI
                    )
                    paths = ["objects/\(moduleName)_0.o"]
                }
                return (paths, runtimeCallbackRawSymbols)
            }
        )
    }

    private func makeEmitter(
        bindings: LLVMCAPIBindings,
        module: KIRModule,
        interner: StringInterner,
        typeSystem: TypeSystem?,
        symbols: SymbolTable?,
        sourceManager: SourceManager?,
        fileFacadeNamesByFileID: [Int32: String],
        reflectionMetadataRecords: [MetadataRecord],
        reflectionMetadataSymbolPrefix: String?,
        linkOnceODRSymbols: Set<SymbolID>,
        maxInstructionsPerObjectPartition: Int,
        profileLinuxLLVMProcessLock: Bool
    ) -> NativeEmitter {
        NativeEmitter(
            target: target,
            optLevel: optLevel,
            debugInfo: debugInfo,
            bindings: bindings,
            reusableContext: reusableContext,
            module: module,
            interner: interner,
            moduleName: moduleName,
            typeSystem: typeSystem,
            symbols: symbols,
            sourceManager: sourceManager,
            fileFacadeNamesByFileID: fileFacadeNamesByFileID,
            reflectionMetadataRecords: reflectionMetadataRecords,
            reflectionMetadataSymbolPrefix: reflectionMetadataSymbolPrefix,
            linkOnceODRSymbols: linkOnceODRSymbols,
            parallelJobs: parallelJobs,
            maxInstructionsPerObjectPartition: maxInstructionsPerObjectPartition,
            phaseTimer: phaseTimer,
            profileLinuxLLVMProcessLock: profileLinuxLLVMProcessLock
        )
    }

    func emitLLVMIR(
        module: KIRModule,
        outputIRPath: String,
        interner: StringInterner,
        typeSystem: TypeSystem? = nil,
        symbols: SymbolTable? = nil,
        sourceManager: SourceManager? = nil,
        fileFacadeNamesByFileID: [Int32: String] = [:],
        reflectionMetadataRecords: [MetadataRecord] = [],
        reflectionMetadataSymbolPrefix: String? = nil
    ) throws {
        try emitNative(
            context: "LLVM IR",
            nativeEmit: { bindings in
                let emitter = withSubPhaseTiming("initEmitter", timer: phaseTimer) {
                    makeEmitter(
                        bindings: bindings,
                        module: module,
                        interner: interner,
                        typeSystem: typeSystem,
                        symbols: symbols,
                        sourceManager: sourceManager,
                        fileFacadeNamesByFileID: fileFacadeNamesByFileID,
                        reflectionMetadataRecords: reflectionMetadataRecords,
                        reflectionMetadataSymbolPrefix: reflectionMetadataSymbolPrefix,
                        linkOnceODRSymbols: [],
                        maxInstructionsPerObjectPartition: CompilerOptions.defaultCodegenPartitionInstructions,
                        profileLinuxLLVMProcessLock: false
                    )
                }
                try emitter.emitLLVMIR(outputPath: outputIRPath)
            }
        )
    }

    private func emitNative<T>(
        context: String,
        nativeEmit: (LLVMCAPIBindings) throws -> T
    ) throws -> T {
        do {
            return try nativeEmit(bindings)
        } catch {
            let reason = describe(error: error)
            diagnostics.error(
                "KSWIFTK-BACKEND-1006",
                "LLVM backend failed to emit \(context): \(reason)",
                range: nil
            )
            throw LLVMBackendError.nativeEmissionFailed(reason)
        }
    }

    private func describe(error: Error) -> String {
        if let backendError = error as? LLVMBackendError {
            switch backendError {
            case .bindingsUnavailable:
                return "backend unavailable"
            case let .nativeEmissionFailed(reason):
                return reason
            }
        }
        return String(describing: error)
    }

}

enum LLVMBackendError: Error {
    case bindingsUnavailable
    case nativeEmissionFailed(String)
}
