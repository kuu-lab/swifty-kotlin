import Foundation

import CompilerCore

extension NativeEmitter {

    typealias PartitionModule = (
        context: LLVMCAPIBindings.LLVMContextRef,
        module: LLVMCAPIBindings.LLVMModuleRef
    )

    /// Whether function bodies may be emitted into per-partition LLVM modules
    /// and merged afterwards. Parallel emission requires the LLVMLinkModules2
    /// binding, more than one worker and function, and a fully materialized
    /// symbol table — lazy imported-metadata loads mutate TypeSystem without
    /// synchronization, so queries during emission are only safe serially.
    /// Debug info keeps the serial path: DIBuilder and DI metadata are
    /// per-module state that cannot be split across worker contexts.
    func canEmitFunctionBodiesInParallel(emittableCount: Int) -> Bool {
        parallelJobs > 1
            && emittableCount > 1
            && !debugInfo
            && bindings.linkModules2Fn != nil
            && symbols?.hasLazySymbolMaterialization != true
    }

    func canEmitMergedFunctionBodiesInParallel(emittableCount: Int) -> Bool {
        canEmitFunctionBodiesInParallel(emittableCount: emittableCount) && bindings.supportsBitcodeContextRemapping
    }

    /// Per-partition private globals (e.g. `str_lit_*` string literals) can
    /// collide by name; LLVM renames them when modules merge. Because the
    /// merge order is fixed, the resulting module — and therefore the object
    /// file — is deterministic.
    ///
    /// Each worker serializes its module and then disposes its own context.
    /// The joining thread eagerly parses in the destination context before
    /// linking: LLVMLinkModules2 does not remap foreign function contexts.
    func emitFunctionBodiesInParallel(
        emittableFunctions: [(KIRFunction, String)],
        arenaOrderedNames: [(KIRFunction, String)],
        runtimeCallbackRawABISymbols: Set<SymbolID>,
        into llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        context: LLVMCAPIBindings.LLVMContextRef
    ) throws {
        let partitionCount = min(parallelJobs, emittableFunctions.count)
        let chunkSize = (emittableFunctions.count + partitionCount - 1) / partitionCount
        // Overload lookup order follows the original arena, not the link-name
        // sorted body partition order. Share the existing exact catalog.
        let catalog = PhaseTimer.measureSubPhase("IR/merged function catalog", timer: phaseTimer) {
            FunctionDeclarationCatalog(rows: arenaOrderedNames, interner: interner)
        }
        let workerCount = (emittableFunctions.count + chunkSize - 1) / chunkSize
        let globalPlan = PhaseTimer.measureSubPhase("IR/merged global catalog", timer: phaseTimer) {
            makeGlobalDeclarationPlan()
        }
        let input = PartitionedEmissionInput(
            emitter: self,
            functions: emittableFunctions,
            catalog: catalog,
            runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
            globalPlan: globalPlan,
            chunkSize: chunkSize,
            workerCount: workerCount
        )
        PhaseTimer.measureSubPhase("IR/partition bodies", timer: phaseTimer) {
            DispatchQueue.concurrentPerform(iterations: workerCount) { index in
                input.runWorker(at: index)
            }
        }
        defer { input.disposeUnmergedBitcode(using: bindings) }
        try input.rethrowFirstError()
        try PhaseTimer.measureSubPhase("IR/partition merge", timer: phaseTimer) {
            for index in 0 ..< workerCount {
                let buffer = try input.takeBitcode(at: index)
                defer { bindings.disposeBitcodeBuffer(buffer) }
                guard let parsed = bindings.parseModuleBitcode(buffer, in: context) else {
                    throw LLVMBackendError.nativeEmissionFailed("Failed to parse codegen partition \(index) in destination LLVM context")
                }
                // LLVMLinkModules2 consumes the same-context parsed module,
                // unconditionally on both success and failure.
                guard bindings.linkModules(destination: llvmModule, source: parsed) else {
                    throw LLVMBackendError.nativeEmissionFailed(
                        "LLVMLinkModules2 failed while merging codegen partition \(index)"
                    )
                }
            }
        }
    }

    func emitPartitionedObjects(
        outputObjectsDir: String,
        moduleName: String,
        serial: Bool = false,
        reportPlan: Bool = false,
        reportLibraryRawSymbols: ((Set<SymbolID>?) -> Void)? = nil,
        providerABI: NativeProviderABIRecorder? = nil
    ) throws -> [String] {
        guard CompilerOptions.isValidModuleName(moduleName) else {
            throw LLVMBackendError.nativeEmissionFailed(CompilerOptions.invalidModuleNameMessage)
        }
        let runtimeCallbackRawABISymbols = Self.collectRuntimeCallbackRawABISymbols(
            module: module,
            interner: interner,
            symbols: symbols,
            phaseTimer: phaseTimer,
            reportLibraryRawSymbols: reportLibraryRawSymbols
        )
        let (arenaOrderedNames, emittableFunctions) = PhaseTimer.measureSubPhase("IR/partition function catalog", timer: phaseTimer) {
            let names = emittableFunctionNames()
            return (names, names.sorted { $0.1 < $1.1 })
        }
        if serial {
            // Keep the existing partition eligibility constraints. In particular,
            // do not silently switch to one large module for a low-memory request.
            if let error = Self.serialPartitionEligibilityError(
                emittableCount: emittableFunctions.count, debugInfo: debugInfo,
                hasLinkModules: bindings.linkModules2Fn != nil,
                lazySymbols: symbols?.hasLazySymbolMaterialization == true
            ) {
                throw LLVMBackendError.nativeEmissionFailed(error)
            }
        } else if !canEmitFunctionBodiesInParallel(emittableCount: emittableFunctions.count) {
            if reportPlan {
                NativeObjectPartitionPlanReceipt.write(NativeObjectPartitionPlanReceipt.unavailableLine(
                    target: targetTripleString(), opt: optLevel.rawValue, reason: "partition-eligibility"
                ))
            }
            let relPath = "objects/\(moduleName)_0.o"
            let objectPath = try NativeArtifactOutputPath.checked(
                moduleName: moduleName, relativePath: "\(moduleName)_0.o", under: outputObjectsDir
            )
            try emitObject(
                outputPath: objectPath, bitcodeOutputPath: nil,
                reportLibraryRawSymbols: reportLibraryRawSymbols, providerABI: providerABI
            )
            return [relPath]
        }

        let workerCount = serial ? 1 : min(parallelJobs, emittableFunctions.count)
        let startupIndices = optLevel == .O0 ? [] : emittableFunctions.indices.filter {
            Self.isStartupReflectionInitializer(interner.resolve(emittableFunctions[$0].0.name))
        }
        let startupSet = Set(startupIndices)
        let optimizedIndices = emittableFunctions.indices.filter { !startupSet.contains($0) }
        func partitions(of indices: [Int], workers: Int) throws -> [[Int]] {
            try Self.planObjectPartitions(
                weights: indices.map { emittableFunctions[$0].0.body.count },
                workerCount: workers,
                maxWeightPerPartition: maxInstructionsPerObjectPartition
            ).map { partition in partition.map { indices[$0] } }
        }
        let optimizedPlan = try partitions(of: optimizedIndices, workers: workerCount).map { ($0, optLevel) }
        let startupPlan = try partitions(of: startupIndices, workers: 1).map { ($0, OptimizationLevel.O0) }
        let plan = optimizedPlan + startupPlan
        let buckets = plan.map { partition in partition.0.map { emittableFunctions[$0] } }
        let partitionCount = buckets.count
        if reportPlan {
            let receipt = NativeObjectPartitionPlanReceipt.measure(
                partitions: plan.map(\.0), instructionBudget: maxInstructionsPerObjectPartition,
                weightAt: { emittableFunctions[$0].0.body.count }
            )
            NativeObjectPartitionPlanReceipt.write(receipt.line(
                target: targetTripleString(), opt: optLevel.rawValue, schedule: serial ? "serial" : "parallel",
                bodyWorkers: workerCount, functions: emittableFunctions.count,
                instructionBudget: maxInstructionsPerObjectPartition, bodyPartitions: partitionCount,
                startupPartitions: startupPlan.count
            ))
        }

        let primaryRelPath = "objects/\(moduleName)_0.o"
        let primaryOutPath = try NativeArtifactOutputPath.checked(
            moduleName: moduleName, relativePath: "\(moduleName)_0.o", under: outputObjectsDir
        )
        let partitionRelPaths = (0 ..< partitionCount).map { "objects/\(moduleName)_\($0 + 1).o" }
        let partitionOutPaths = try (0 ..< partitionCount).map {
            try NativeArtifactOutputPath.checked(
                moduleName: moduleName, relativePath: "\(moduleName)_\($0 + 1).o", under: outputObjectsDir
            )
        }

        let catalog = PhaseTimer.measureSubPhase("IR/partition declaration catalog", timer: phaseTimer) {
            FunctionDeclarationCatalog(rows: arenaOrderedNames, interner: interner)
        }
        let globalPlan = PhaseTimer.measureSubPhase("IR/partition global catalog", timer: phaseTimer) {
            makeGlobalDeclarationPlan()
        }
        let lockProfile = makeLinuxLLVMProcessLockProfile()
        let driver = PartitionedObjectEmissionDriver(
            emitter: self,
            lockProfile: lockProfile,
            buckets: buckets,
            catalog: catalog,
            globalPlan: globalPlan,
            optimizationLevels: plan.map(\.1),
            outputPaths: partitionOutPaths,
            runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
            providerABI: providerABI
        )

        if serial {
            defer {
                if let lockProfile {
                    reportLinuxLLVMProcessLockProfile(lockProfile, logicalWorkers: 1, objectPartitions: partitionCount + 1)
                }
            }
            try PhaseTimer.measureSubPhase("IR+obj/partition serial", timer: phaseTimer) {
                // Each worker disposes its module/context before returning.
                // The primary object never overlaps a function partition.
                try Self.runSerialObjectPartitions(
                    primary: {
                        driver.runPrimaryGlobalsWorker(outputPath: primaryOutPath, workerIndex: 0)
                        try driver.rethrowFirstError()
                    },
                    next: { driver.claimNextPartition() },
                    emit: { partitionIndex in
                        driver.runPartitionWorker(at: partitionIndex, workerIndex: 0)
                        try driver.rethrowFirstError()
                    }
                )
            }
        } else {
            PhaseTimer.measureSubPhase("IR+obj/partition parallel", timer: phaseTimer) {
                DispatchQueue.concurrentPerform(iterations: workerCount + 1) { taskIndex in
                    if taskIndex == workerCount {
                        driver.runPrimaryGlobalsWorker(outputPath: primaryOutPath, workerIndex: taskIndex)
                    } else {
                        while let partitionIndex = driver.claimNextPartition() {
                            driver.runPartitionWorker(at: partitionIndex, workerIndex: taskIndex)
                        }
                    }
                }
            }
        }
        if !serial, let lockProfile {
            reportLinuxLLVMProcessLockProfile(lockProfile, logicalWorkers: workerCount + 1, objectPartitions: partitionCount + 1)
        }
        try driver.rethrowFirstError()
        return [primaryRelPath] + partitionRelPaths
    }

    static func serialPartitionEligibilityError(
        emittableCount: Int, debugInfo: Bool, hasLinkModules: Bool, lazySymbols: Bool
    ) -> String? {
        if emittableCount <= 1 { return "serial library partitions require multiple functions" }
        if debugInfo { return "serial library partitions do not support debug info" }
        if !hasLinkModules { return "serial library partitions require LLVM partition support" }
        if lazySymbols { return "serial library partitions require fully materialized symbols" }
        return nil
    }

    static func runSerialObjectPartitions(
        primary: () throws -> Void, next: () -> Int?, emit: (Int) throws -> Void
    ) rethrows {
        try primary()
        while let index = next() {
            try emit(index)
        }
    }

    static func isStartupReflectionInitializer(_ name: String) -> Bool {
        name.hasPrefix("__ctor_reflect_init_")
    }

    static func planObjectPartitions(weights: [Int], workerCount: Int, maxWeightPerPartition: Int) throws -> [[Int]] {
        guard let plan = LeanNativeObjectPartitionPlanner.plan(
            weights: weights, workerCount: workerCount, maxWeightPerPartition: maxWeightPerPartition
        ) else {
            throw LLVMBackendError.nativeEmissionFailed("unable to plan native object partitions with the bundled Lean runtime")
        }
        return plan
    }

    fileprivate func emitPrimaryGlobalsObject(
        outputPath: String, globalPlan: GlobalDeclarationPlan,
        lockProfile: LinuxLLVMProcessLockProfile?, workerIndex: Int,
        providerABI: NativeProviderABIRecorder?
    ) throws {
        guard let context = bindings.createContext() else {
            throw LLVMBackendError.nativeEmissionFailed("LLVMContextCreate returned null")
        }
        guard let llvmModule = bindings.createModule(name: "kswiftk_globals", context: context) else {
            bindings.disposeContext(context)
            throw LLVMBackendError.nativeEmissionFailed("LLVMModuleCreateWithNameInContext returned null")
        }
        defer {
            bindings.disposeModule(llvmModule)
            bindings.disposeContext(context)
        }
        guard let int64Type = bindings.int64Type(context: context) else {
            throw LLVMBackendError.nativeEmissionFailed("LLVMInt64TypeInContext returned null")
        }
        var globalVariables = declareGlobals(
            llvmModule: llvmModule,
            int64Type: int64Type,
            emitDefinitions: true,
            definitionsUsedOnlyByOtherObjects: true,
            plan: globalPlan
        )
        ensureImportedGlobalReferences(
            llvmModule: llvmModule,
            int64Type: int64Type,
            emitDefinitions: true,
            globalVariables: &globalVariables,
            plan: globalPlan
        )
        RuntimeReflectionMetadataEmitter.emitGlobals(
            records: reflectionMetadataRecords,
            bindings: bindings,
            module: llvmModule,
            context: context,
            int64Type: int64Type,
            symbolPrefix: reflectionMetadataSymbolPrefix
        )
        try emitModuleToObjectFile(
            llvmModule: llvmModule, outputPath: outputPath,
            lockProfile: lockProfile, workerIndex: workerIndex, partitionIndex: 0, providerABI: providerABI
        )
    }

    fileprivate func emitModuleToObjectFile(
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        outputPath: String,
        optLevel moduleOptLevel: OptimizationLevel? = nil,
        lockProfile: LinuxLLVMProcessLockProfile?, workerIndex: Int, partitionIndex: Int,
        providerABI: NativeProviderABIRecorder?
    ) throws {
        let level = moduleOptLevel ?? optLevel
        try CodegenCriticalSection.withLinuxLLVMProcessLock(
            target: target, profile: lockProfile,
            label: "\(partitionIndex == 0 ? "primary" : "partition")\tworker=\(workerIndex)\tpartition=\(partitionIndex)\topt=\(level.rawValue)"
        ) {
            let targetMachine = try configuredTargetMachine(for: llvmModule, optLevel: level)
            defer { bindings.disposeTargetMachine(targetMachine) }
            if let error = bindings.optimizeModule(llvmModule, targetMachine: targetMachine, optLevel: level) {
                throw LLVMBackendError.nativeEmissionFailed(error)
            }
            providerABI?.record(module: llvmModule, bindings: bindings, outputPath: outputPath)
            if let errorMessage = bindings.emitObject(targetMachine: targetMachine, module: llvmModule, outputPath: outputPath) {
                throw LLVMBackendError.nativeEmissionFailed(errorMessage)
            }
        }
    }

    func emitFunctionPartitionModule(
        functions: ArraySlice<(KIRFunction, String)>,
        runtimeCallbackRawABISymbols: Set<SymbolID>,
        catalog: FunctionDeclarationCatalog? = nil
    ) throws -> PartitionModule {
        try emitFunctionPartitionModule(
            functions: functions, runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
            catalog: catalog, globalPlan: nil
        )
    }

    func emitFunctionPartitionModule(
        functions: ArraySlice<(KIRFunction, String)>,
        runtimeCallbackRawABISymbols: Set<SymbolID>,
        catalog: FunctionDeclarationCatalog?,
        globalPlan: GlobalDeclarationPlan?
    ) throws -> PartitionModule {
        guard let context = bindings.createContext() else {
            throw LLVMBackendError.nativeEmissionFailed("LLVMContextCreate returned null")
        }
        guard let llvmModule = bindings.createModule(name: "kswiftk_module_partition", context: context) else {
            bindings.disposeContext(context)
            throw LLVMBackendError.nativeEmissionFailed("LLVMModuleCreateWithNameInContext returned null")
        }
        do {
            guard let int64Type = bindings.int64Type(context: context),
                  let outThrownPointerType = bindings.pointerType(int64Type, addressSpace: 0)
            else {
                throw LLVMBackendError.nativeEmissionFailed("partition LLVM type creation returned null")
            }
            let typeLowering = makeLLVMTypeLowering(context: context, int64Type: int64Type)
            var globalVariables = declareGlobals(
                llvmModule: llvmModule,
                int64Type: int64Type,
                emitDefinitions: false,
                plan: globalPlan
            )
            ensureImportedGlobalReferences(
                llvmModule: llvmModule,
                int64Type: int64Type,
                emitDefinitions: false,
                globalVariables: &globalVariables,
                plan: globalPlan
            )
            let definedSymbols = Set(functions.map { $0.0.symbol })
            let internalFunctions: InternalFunctionAccess
            let internalSignatures: [SymbolID: (parameters: [TypeID], returnType: TypeID)]
            let internalFunctionsByLookupKey: [FunctionLookupKey: [KIRFunction]]
            if let catalog, catalog.supportsDemandDeclarations {
                let declarations = DemandFunctionDeclarations(catalog: catalog, ownedSymbols: definedSymbols) { entry, isDefinedHere in
                    try self.declareFunction(
                        entry.function, linkName: entry.linkName, llvmModule: llvmModule,
                        int64Type: int64Type, outThrownPointerType: outThrownPointerType,
                        typeLowering: typeLowering, runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
                        isDefinedHere: isDefinedHere
                    )
                }
                try declarations.declareOwnedFunctions()
                internalFunctions = .demand(declarations)
                internalSignatures = catalog.signatures
                internalFunctionsByLookupKey = catalog.functionsByLookupKey
            } else {
                let declared = try declareFunctions(
                    llvmModule: llvmModule,
                    int64Type: int64Type,
                    outThrownPointerType: outThrownPointerType,
                    typeLowering: typeLowering,
                    runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
                    definedSymbols: definedSymbols
                )
                internalFunctions = .eager(declared.internalFunctions)
                internalSignatures = declared.internalSignatures
                internalFunctionsByLookupKey = declared.internalFunctionsByLookupKey
            }
            let nameCounter = GeneratedNameCounter()
            for (function, _) in functions {
                guard let llvmFunction = internalFunctions[function.symbol] else {
                    try internalFunctions.rethrowFirstError()
                    continue
                }
                let usesRuntimeCallbackRawABI = runtimeCallbackRawABISymbols.contains(function.symbol)
                let returnsRawStringRuntimeCallback = usesRuntimeCallbackRawABI
                    && isStringAggregateType(
                        function.returnType,
                        typeSystem: typeSystem,
                        hasStringLowering: typeLowering != nil
                    )
                try FunctionEmissionContext(
                    emitter: self,
                    function: function,
                    llvmFunction: llvmFunction,
                    llvmModule: llvmModule,
                    context: context,
                    int64Type: int64Type,
                    typeLowering: typeLowering,
                    outThrownPointerType: outThrownPointerType,
                    internalFunctions: internalFunctions,
                    internalSignatures: internalSignatures,
                    internalFunctionsByLookupKey: internalFunctionsByLookupKey,
                    globalVariables: globalVariables,
                    runtimeCallbackRawReturnSymbols: runtimeCallbackRawABISymbols,
                    usesRuntimeCallbackRawABI: usesRuntimeCallbackRawABI,
                    returnsRawStringRuntimeCallback: returnsRawStringRuntimeCallback,
                    nameCounter: nameCounter,
                    diContext: nil
                ).emitBody()
                try internalFunctions.rethrowFirstError()
            }
            return (context: context, module: llvmModule)
        } catch {
            bindings.disposeModule(llvmModule)
            bindings.disposeContext(context)
            throw error
        }
    }

    /// Shared inputs and ordered result slots for the emission workers.
    /// `@unchecked Sendable`: each worker mutates only its private LLVM
    /// context/module and its own result slot under `lock`. Every shared
    /// reference is read-only during body emission (KIR arena, emitter fields)
    /// or internally synchronized (SymbolTable, StringInterner); TypeSystem is
    /// read-only here because `canEmitFunctionBodiesInParallel` requires the
    /// lazy imported-state machinery to be absent.
    private final class PartitionedEmissionInput: @unchecked Sendable {
        let emitter: NativeEmitter
        let functions: [(KIRFunction, String)]
        let catalog: FunctionDeclarationCatalog
        let runtimeCallbackRawABISymbols: Set<SymbolID>
        let globalPlan: GlobalDeclarationPlan
        let chunkSize: Int
        private let lock = NSLock()
        private var slots: [Result<LLVMCAPIBindings.LLVMMemoryBufferRef, any Error>?]

        init(
            emitter: NativeEmitter,
            functions: [(KIRFunction, String)],
            catalog: FunctionDeclarationCatalog,
            runtimeCallbackRawABISymbols: Set<SymbolID>,
            globalPlan: GlobalDeclarationPlan,
            chunkSize: Int,
            workerCount: Int
        ) {
            self.emitter = emitter
            self.functions = functions
            self.catalog = catalog
            self.runtimeCallbackRawABISymbols = runtimeCallbackRawABISymbols
            self.globalPlan = globalPlan
            self.chunkSize = chunkSize
            slots = Array(repeating: nil, count: workerCount)
        }

        func runWorker(at index: Int) {
            let start = index * chunkSize
            let end = min(start + chunkSize, functions.count)
            let result: Result<PartitionModule, any Error>
            do {
                result = .success(try emitter.makePartitionEmitter().emitFunctionPartitionModule(
                    functions: functions[start ..< end],
                    runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
                    catalog: catalog, globalPlan: globalPlan
                ))
            } catch {
                result = .failure(error)
            }
            let bitcode = result.flatMap { partition -> Result<LLVMCAPIBindings.LLVMMemoryBufferRef, any Error> in
                defer {
                    emitter.bindings.disposeModule(partition.module)
                    emitter.bindings.disposeContext(partition.context)
                }
                guard let buffer = emitter.bindings.serializeModuleBitcode(partition.module) else {
                    return .failure(LLVMBackendError.nativeEmissionFailed("Failed to serialize codegen partition \(index)"))
                }
                return .success(buffer)
            }
            lock.lock()
            slots[index] = bitcode
            lock.unlock()
        }

        func rethrowFirstError() throws {
            lock.lock()
            defer { lock.unlock() }
            for slot in slots {
                if case let .failure(error) = slot {
                    throw error
                }
            }
        }

        /// Transfers ownership of one buffer to the joining thread.
        func takeBitcode(at index: Int) throws -> LLVMCAPIBindings.LLVMMemoryBufferRef {
            lock.lock()
            defer { lock.unlock() }
            guard let slot = slots[index] else {
                throw LLVMBackendError.nativeEmissionFailed("codegen partition \(index) produced no bitcode")
            }
            let buffer = try slot.get()
            slots[index] = nil
            return buffer
        }

        func disposeUnmergedBitcode(using bindings: LLVMCAPIBindings) {
            lock.lock()
            let remaining = slots
            slots = Array(repeating: nil, count: slots.count)
            lock.unlock()
            for slot in remaining {
                guard case let .success(buffer) = slot else { continue }
                bindings.disposeBitcodeBuffer(buffer)
            }
        }
    }

    private final class PartitionedObjectEmissionDriver: @unchecked Sendable {
        let emitter: NativeEmitter
        let lockProfile: LinuxLLVMProcessLockProfile?
        let buckets: [[(KIRFunction, String)]]
        let catalog: FunctionDeclarationCatalog
        let globalPlan: GlobalDeclarationPlan
        let optimizationLevels: [OptimizationLevel]
        let outputPaths: [String]
        let runtimeCallbackRawABISymbols: Set<SymbolID>
        let providerABI: NativeProviderABIRecorder?
        private let lock = NSLock()
        private var errors: [any Error] = []
        private var nextPartitionIndex = 0

        init(
            emitter: NativeEmitter,
            lockProfile: LinuxLLVMProcessLockProfile?,
            buckets: [[(KIRFunction, String)]],
            catalog: FunctionDeclarationCatalog,
            globalPlan: GlobalDeclarationPlan,
            optimizationLevels: [OptimizationLevel],
            outputPaths: [String],
            runtimeCallbackRawABISymbols: Set<SymbolID>,
            providerABI: NativeProviderABIRecorder?
        ) {
            self.emitter = emitter
            self.lockProfile = lockProfile
            self.buckets = buckets
            self.catalog = catalog
            self.globalPlan = globalPlan
            self.optimizationLevels = optimizationLevels
            self.outputPaths = outputPaths
            self.runtimeCallbackRawABISymbols = runtimeCallbackRawABISymbols
            self.providerABI = providerABI
        }

        func claimNextPartition() -> Int? {
            lock.lock()
            defer { lock.unlock() }
            guard errors.isEmpty, nextPartitionIndex < buckets.count else { return nil }
            let index = nextPartitionIndex
            nextPartitionIndex += 1
            return index
        }

        func runPrimaryGlobalsWorker(outputPath: String, workerIndex: Int) {
            do {
                try emitter.emitPrimaryGlobalsObject(
                    outputPath: outputPath, globalPlan: globalPlan,
                    lockProfile: lockProfile, workerIndex: workerIndex, providerABI: providerABI
                )
            } catch {
                recordError(error)
            }
        }

        func runPartitionWorker(at index: Int, workerIndex: Int) {
            let emitter = self.emitter.makePartitionEmitter()
            do {
                let partition = try emitter.emitFunctionPartitionModule(
                    functions: ArraySlice(buckets[index]),
                    runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
                    catalog: catalog,
                    globalPlan: globalPlan
                )
                defer {
                    emitter.bindings.disposeModule(partition.module)
                    emitter.bindings.disposeContext(partition.context)
                }
                try emitter.emitModuleToObjectFile(
                    llvmModule: partition.module,
                    outputPath: outputPaths[index],
                    optLevel: optimizationLevels[index],
                    lockProfile: lockProfile, workerIndex: workerIndex, partitionIndex: index + 1,
                    providerABI: providerABI
                )
            } catch {
                recordError(error)
            }
        }

        private func recordError(_ error: any Error) {
            lock.lock()
            errors.append(error)
            lock.unlock()
        }

        func rethrowFirstError() throws {
            lock.lock()
            let first = errors.first
            lock.unlock()
            if let first {
                throw first
            }
        }
    }
}
