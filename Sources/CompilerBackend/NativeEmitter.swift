import Foundation
import RuntimeABI

import CompilerCore

final class GeneratedNameCounter {
    private var value: Int32 = 0

    func next() -> Int32 {
        let current = value
        value += 1
        return current
    }

    func nextName(_ prefix: String) -> String {
        "\(prefix)\(next())"
    }
}

final class NativeEmitter {
    static let dwarfLangC99: UInt32 = 11
    static let dwarfATESigned: UInt32 = 5

    static let functionValueInvokeCallees: Set<String> = Set([
        "kk_function_invoke", "kk_function_invoke_0",
        "kk_function_invoke_2", "kk_function_invoke_3", "kk_function_invoke_4",
        "kk_function_invoke_5", "kk_function_invoke_6",
        "kk_suspend_function_invoke", "kk_suspend_function_invoke_0", "kk_suspend_function_invoke_2",
        "kk_suspend_function_invoke_3", "kk_suspend_function_invoke_4", "kk_suspend_function_invoke_5",
        "kk_suspend_function_invoke_6",
    ] + (7...22).map { "kk_function_invoke_\($0)" })

    static let runtimeABIFunctionByName: [String: RuntimeABIFunctionSpec] = {
        Dictionary(uniqueKeysWithValues: RuntimeABISpec.allFunctions.map { ($0.name, $0) })
    }()

    struct LLVMFunction {
        let value: LLVMCAPIBindings.LLVMValueRef
        let type: LLVMCAPIBindings.LLVMTypeRef
    }

    struct FunctionLookupKey: Hashable {
        let name: String
        let parameterCount: Int
    }

    struct DebugInfoContext {
        let diBuilder: LLVMCAPIBindings.LLVMDIBuilderRef
        let file: LLVMCAPIBindings.LLVMMetadataRef
        let subprograms: [SymbolID: LLVMCAPIBindings.LLVMMetadataRef]
        let diFiles: [FileID: LLVMCAPIBindings.LLVMMetadataRef]
        let sourceLocationPlans: [SymbolID: LeanNativeSourceLocationPlanner.Plan]
        let int64DIType: LLVMCAPIBindings.LLVMMetadataRef?
    }

    let phaseTimer: PhaseTimer?
    let profileLinuxLLVMProcessLock: Bool
    let target: TargetTriple
    let optLevel: OptimizationLevel
    let debugInfo: Bool
    let bindings: LLVMCAPIBindings
    let reusableContext: LLVMCAPIBindings.LLVMContextRef?
    let module: KIRModule
    let declaredGlobalsBySymbol: [SymbolID: KIRGlobal]
    // KIR is read-only throughout this emitter's lifetime. All object
    // partitions share the same syntactic reference candidates. Each LLVM
    // context still performs its own imported-global declaration work.
    let importedGlobalReferenceCandidates: Set<SymbolID>
    let threadLocalGCGlobalSymbols: Set<SymbolID>
    let interner: StringInterner
    let moduleName: String
    let typeSystem: TypeSystem?
    let symbols: SymbolTable?
    let externalFunctionSymbolsByLinkName: [String: SymbolID]
    let sourceManager: SourceManager?
    let fileFacadeNamesByFileID: [Int32: String]
    let reflectionMetadataRecords: [MetadataRecord]
    let reflectionMetadataSymbolPrefix: String?
    let linkOnceODRSymbols: Set<SymbolID>
    let parallelJobs: Int
    let maxInstructionsPerObjectPartition: Int

    init(
        target: TargetTriple,
        optLevel: OptimizationLevel,
        debugInfo: Bool,
        bindings: LLVMCAPIBindings,
        reusableContext: LLVMCAPIBindings.LLVMContextRef? = nil,
        module: KIRModule,
        interner: StringInterner,
        moduleName: String = "main",
        typeSystem: TypeSystem? = nil,
        symbols: SymbolTable? = nil,
        sourceManager: SourceManager? = nil,
        fileFacadeNamesByFileID: [Int32: String] = [:],
        reflectionMetadataRecords: [MetadataRecord] = [],
        reflectionMetadataSymbolPrefix: String? = nil,
        linkOnceODRSymbols: Set<SymbolID> = [],
        parallelJobs: Int = 1,
        maxInstructionsPerObjectPartition: Int = CompilerOptions.defaultCodegenPartitionInstructions,
        phaseTimer: PhaseTimer? = nil,
        profileLinuxLLVMProcessLock: Bool = false
    ) {
        self.phaseTimer = phaseTimer
        self.profileLinuxLLVMProcessLock = profileLinuxLLVMProcessLock
        self.target = target
        self.optLevel = optLevel
        self.debugInfo = debugInfo
        self.bindings = bindings
        self.reusableContext = reusableContext
        self.module = module
        var declaredGlobalsBySymbol: [SymbolID: KIRGlobal] = [:]
        var threadLocalGCGlobalSymbols: Set<SymbolID> = []
        for case let .global(global) in module.arena.declarations {
            if declaredGlobalsBySymbol[global.symbol] == nil {
                declaredGlobalsBySymbol[global.symbol] = global
            }
            if global.isThreadLocal {
                threadLocalGCGlobalSymbols.insert(global.symbol)
            }
        }
        self.declaredGlobalsBySymbol = declaredGlobalsBySymbol
        let references = Self.collectReferenceInventory(module: module)
        self.importedGlobalReferenceCandidates = references.importedGlobals
        self.threadLocalGCGlobalSymbols = threadLocalGCGlobalSymbols
        self.interner = interner
        self.moduleName = moduleName
        self.typeSystem = typeSystem
        self.symbols = symbols
        var externalFunctionSymbolsByLinkName: [String: SymbolID] = [:]
        // Only external-address constants can consult this inventory. The
        // string-literal callback normally returns through the runtime ABI
        // catalog before consulting it; keep the conservative path if that
        // catalog entry is ever unavailable.
        if references.hasExternalAddress || Self.runtimeABIFunctionByName["__kk_string_literal_from_utf8"] == nil {
            var ambiguousLinkNames: Set<String> = []
            for symbol in symbols?.symbols(ofKind: .function) ?? [] {
                guard let linkName = symbols?.externalLinkNameIfKnown(for: symbol),
                      !linkName.isEmpty,
                      !ambiguousLinkNames.contains(linkName)
                else {
                    continue
                }
                if externalFunctionSymbolsByLinkName[linkName] != nil {
                    externalFunctionSymbolsByLinkName.removeValue(forKey: linkName)
                    ambiguousLinkNames.insert(linkName)
                } else {
                    externalFunctionSymbolsByLinkName[linkName] = symbol
                }
            }
        }
        self.externalFunctionSymbolsByLinkName = externalFunctionSymbolsByLinkName
        self.sourceManager = sourceManager
        self.fileFacadeNamesByFileID = fileFacadeNamesByFileID
        self.reflectionMetadataRecords = reflectionMetadataRecords
        self.reflectionMetadataSymbolPrefix = reflectionMetadataSymbolPrefix
        self.linkOnceODRSymbols = linkOnceODRSymbols
        self.parallelJobs = parallelJobs
        self.maxInstructionsPerObjectPartition = maxInstructionsPerObjectPartition
    }

    private init(copying other: NativeEmitter) {
        phaseTimer = other.phaseTimer
        profileLinuxLLVMProcessLock = other.profileLinuxLLVMProcessLock
        target = other.target
        optLevel = other.optLevel
        debugInfo = other.debugInfo
        bindings = other.bindings
        reusableContext = other.reusableContext
        module = other.module
        declaredGlobalsBySymbol = other.declaredGlobalsBySymbol
        importedGlobalReferenceCandidates = other.importedGlobalReferenceCandidates
        threadLocalGCGlobalSymbols = other.threadLocalGCGlobalSymbols
        interner = other.interner
        moduleName = other.moduleName
        typeSystem = other.typeSystem
        symbols = other.symbols
        externalFunctionSymbolsByLinkName = other.externalFunctionSymbolsByLinkName
        sourceManager = other.sourceManager
        fileFacadeNamesByFileID = other.fileFacadeNamesByFileID
        reflectionMetadataRecords = other.reflectionMetadataRecords
        reflectionMetadataSymbolPrefix = other.reflectionMetadataSymbolPrefix
        linkOnceODRSymbols = other.linkOnceODRSymbols
        parallelJobs = other.parallelJobs
        maxInstructionsPerObjectPartition = other.maxInstructionsPerObjectPartition
    }

    func makePartitionEmitter() -> NativeEmitter {
        NativeEmitter(copying: self)
    }

    static func collectRuntimeCallbackRawStringReturnSymbols(
        module: KIRModule,
        interner: StringInterner,
        typeSystem: TypeSystem?,
        symbols: SymbolTable? = nil,
        libraryRawSymbols: Set<SymbolID>? = nil,
        phaseTimer: PhaseTimer? = nil
    ) -> Set<SymbolID> {
        let rawSymbols = libraryRawSymbols ?? collectRuntimeCallbackRawABISymbols(
            module: module, interner: interner, symbols: symbols, phaseTimer: phaseTimer
        )
        guard let typeSystem else { return [] }
        return Set(module.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .function(function) = declaration else { return nil }
            guard rawSymbols.contains(function.symbol) else { return nil }
            guard case .stringStruct = typeSystem.kind(of: function.returnType) else { return nil }
            return function.symbol
        })
    }

    static func collectRuntimeCallbackRawABISymbols(
        module: KIRModule,
        interner: StringInterner,
        symbols: SymbolTable? = nil,
        phaseTimer: PhaseTimer? = nil,
        reportLibraryRawSymbols: ((Set<SymbolID>?) -> Void)? = nil
    ) -> Set<SymbolID> {
        let canReuse = reportLibraryRawSymbols != nil && symbols?.hasLazySymbolMaterialization != true
        let selection = PhaseTimer.measureSubPhase("runtime callback ABI discovery", timer: phaseTimer) {
            discoverRuntimeCallbackRawABI(module: module, interner: interner, symbols: symbols)
        }
        if let reportLibraryRawSymbols {
            // Native emission and library metadata share immutable names and
            // symbols only after lazy discovery is gone. An unresolved name
            // can become valid as later backend names are interned.
            reportLibraryRawSymbols(canReuse && !selection.needsNameRescan && symbols?.hasLazySymbolMaterialization != true
                ? selection.symbols : nil)
        }
        return selection.symbols
    }

    private static func discoverRuntimeCallbackRawABI(
        module: KIRModule,
        interner: StringInterner,
        symbols: SymbolTable?
    ) -> (symbols: Set<SymbolID>, needsNameRescan: Bool) {
        let callbackArgumentPositionsByCallee = runtimeCallbackArgumentPositionsByCallee(interner: interner)
        guard !callbackArgumentPositionsByCallee.isEmpty else {
            return ([], false)
        }

        let notNullCallee = interner.intern("kk_op_notnull")
        let callableTagCallees: Set<InternedString> = [
            interner.intern("kk_callable_ref_tag_kfunction"),
            interner.intern("kk_callable_ref_tag_kproperty"),
        ]
        let packedValueCallees: Set<InternedString> = [
            interner.intern("kk_array_set"),
            interner.intern("kk_coroutine_launcher_arg_set"),
        ]
        var topLevelStringCallableRefThunkSymbols: Set<SymbolID> = []
        var needsTopLevelNameRescan = false
        var lambdaSymbols: Set<SymbolID> = []
        var globalSymbols: Set<SymbolID> = []
        var rawSymbols: Set<SymbolID> = []
        for declaration in module.arena.declarations {
            switch declaration {
            case let .function(function):
                let name = interner.resolve(function.name)
                // Nonempty names are immutable. If an ID is unresolved (or empty),
                // retain the original later scan rather than snapshotting emptiness.
                if name.isEmpty {
                    needsTopLevelNameRescan = true
                } else if name.hasPrefix("kk_top_level_string_callable_ref_") {
                    topLevelStringCallableRefThunkSymbols.insert(function.symbol)
                }
                // The anonymous predicate reads the immutable symbol record,
                // independently of the name/prefix and lazy signature metadata.
                let isAnonymous = symbols?.isAnonymousFunction(function.symbol, interner: interner) == true
                if isAnonymous {
                    rawSymbols.insert(function.symbol)
                }
                if name.hasPrefix("kk_lambda_") || isAnonymous {
                    lambdaSymbols.insert(function.symbol)
                }
            case let .global(global):
                globalSymbols.insert(global.symbol)
            case .nominalType:
                break
            }
        }
        if needsTopLevelNameRescan {
            topLevelStringCallableRefThunkSymbols = Set(module.arena.declarations.compactMap { declaration -> SymbolID? in
                guard case let .function(function) = declaration,
                      interner.resolve(function.name).hasPrefix("kk_top_level_string_callable_ref_")
                else {
                    return nil
                }
                return function.symbol
            })
        }
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration else {
                continue
            }
            // Build the complete alias graph only if this function has a
            // root that can contribute a callback. Forward edges and cycles
            // still see the same complete body as the eager graph.
            var cachedAliasSources: [KIRExprID: [KIRExprID]]?
            func collectSymbolRefs(reaching root: KIRExprID, where isIncluded: (SymbolID) -> Bool) {
                let aliasSources: [KIRExprID: [KIRExprID]]
                if let cachedAliasSources {
                    aliasSources = cachedAliasSources
                } else {
                    aliasSources = Self.valueAliasSources(
                        in: function.body,
                        notNullCallee: notNullCallee,
                        callableTagCallees: callableTagCallees
                    )
                    cachedAliasSources = aliasSources
                }
                var visited: Set<KIRExprID> = []
                var pending = [root]
                while let exprID = pending.popLast() {
                    guard visited.insert(exprID).inserted else { continue }
                    if case let .symbolRef(symbol)? = module.arena.expr(exprID),
                       isIncluded(symbol)
                    {
                        rawSymbols.insert(symbol)
                    }
                    pending.append(contentsOf: aliasSources[exprID] ?? [])
                }
            }
            for instruction in function.body {
                switch instruction {
                case let .copy(from, to):
                    if !topLevelStringCallableRefThunkSymbols.isEmpty,
                       case let .symbolRef(globalSymbol)? = module.arena.expr(to),
                       globalSymbols.contains(globalSymbol)
                    {
                        collectSymbolRefs(reaching: from, where: topLevelStringCallableRefThunkSymbols.contains)
                    }

                case let .storeGlobal(value, globalSymbol):
                    if !topLevelStringCallableRefThunkSymbols.isEmpty,
                       globalSymbols.contains(globalSymbol) {
                        collectSymbolRefs(reaching: value, where: topLevelStringCallableRefThunkSymbols.contains)
                    }

                case let .call(_, callee, arguments, _, _, _, _, _):
                    if !lambdaSymbols.isEmpty,
                       packedValueCallees.contains(callee), arguments.count == 3 {
                        collectSymbolRefs(reaching: arguments[2], where: lambdaSymbols.contains)
                    }
                    guard let callbackPositions = callbackArgumentPositionsByCallee[callee] else {
                        continue
                    }
                    for position in callbackPositions where arguments.indices.contains(position) {
                        collectSymbolRefs(reaching: arguments[position], where: { _ in true })
                    }

                case let .returnValue(value):
                    if !lambdaSymbols.isEmpty {
                        collectSymbolRefs(reaching: value, where: lambdaSymbols.contains)
                    }

                default:
                    continue
                }
            }
        }
        if !rawSymbols.isEmpty {
            struct FunctionABIKey: Hashable {
                let name: InternedString
                let parameterCount: Int
            }

            var rawCallbackKeys: Set<FunctionABIKey> = []
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration,
                      rawSymbols.contains(function.symbol),
                      Self.isSyntheticCallbackFunction(function, symbols: symbols)
                else {
                    continue
                }
                rawCallbackKeys.insert(FunctionABIKey(
                    name: function.name,
                    parameterCount: function.params.count
                ))
            }
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else {
                    continue
                }
                let key = FunctionABIKey(name: function.name, parameterCount: function.params.count)
                if rawCallbackKeys.contains(key), Self.isSyntheticCallbackFunction(function, symbols: symbols) {
                    rawSymbols.insert(function.symbol)
                }
            }
        }

        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration,
                  isThrowableToStringFunction(function, interner: interner, symbols: symbols)
            else {
                continue
            }
            rawSymbols.insert(function.symbol)
        }

        return (rawSymbols, needsTopLevelNameRescan)
    }

    private static func valueAliasSources(
        in body: [KIRInstruction],
        notNullCallee: InternedString,
        callableTagCallees: Set<InternedString>
    ) -> [KIRExprID: [KIRExprID]] {
        var sources: [KIRExprID: [KIRExprID]] = [:]
        for instruction in body {
            switch instruction {
            case let .copy(from, to):
                sources[to, default: []].append(from)
            case let .nullAssert(operand, result):
                sources[result, default: []].append(operand)
            case let .call(_, callee, arguments, result, _, _, _, _):
                if callee == notNullCallee, arguments.count == 1, let result {
                    sources[result, default: []].append(arguments[0])
                } else if callableTagCallees.contains(callee), let callable = arguments.first, let result {
                    sources[result, default: []].append(callable)
                }
            default:
                continue
            }
        }
        return sources
    }

    private static func isThrowableToStringFunction(
        _ function: KIRFunction,
        interner: StringInterner,
        symbols: SymbolTable?
    ) -> Bool {
        guard interner.resolve(function.name) == "toString",
              let symbols,
              isThrowableToStringSymbol(function.symbol, interner: interner, symbols: symbols)
        else {
            return false
        }
        return true
    }

    static func isThrowableToStringSymbol(
        _ symbol: SymbolID,
        interner: StringInterner,
        symbols: SymbolTable
    ) -> Bool {
        guard let owner = symbols.parentSymbol(for: symbol) else {
            return false
        }
        return isThrowableClassSymbol(owner, interner: interner, symbols: symbols)
    }

    static func isThrowableType(
        _ type: TypeID?,
        typeSystem: TypeSystem,
        interner: StringInterner,
        symbols: SymbolTable
    ) -> Bool {
        guard let type,
              case let .classType(classType) = typeSystem.kind(of: type)
        else {
            return false
        }
        return isThrowableClassSymbol(
            classType.classSymbol,
            interner: interner,
            symbols: symbols
        )
    }

    private static func isThrowableClassSymbol(
        _ symbol: SymbolID,
        interner: StringInterner,
        symbols: SymbolTable
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        var visited: Set<SymbolID> = []
        var pending = [symbol]
        while let candidate = pending.popLast() {
            guard visited.insert(candidate).inserted,
                  let symbolInfo = symbols.symbol(candidate)
            else {
                continue
            }
            if symbolInfo.fqName == knownNames.kotlinThrowableFQName {
                return true
            }
            pending.append(contentsOf: symbols.directSupertypes(for: candidate))
        }
        return false
    }

    private static func isSyntheticCallbackFunction(
        _ function: KIRFunction,
        symbols: SymbolTable?
    ) -> Bool {
        guard let symbols else { return true }
        guard let symbolInfo = symbols.symbol(function.symbol) else { return false }
        return symbolInfo.flags.contains(.synthetic)
    }

    // Retain ABI declaration order and keep interning local to each compiler context.
    private static let runtimeCallbackArgumentPositionRows: [(name: String, positions: [Int])] = {
        var rows: [(name: String, positions: [Int])] = []
        for spec in RuntimeABISpec.allFunctions {
            if spec.name == "kk_object_register_itable_method"
                || spec.name == "kk_object_register_vtable_method"
                || spec.name == "kk_object_register_any_to_string"
                || spec.name.hasPrefix("__kk_kfunction_create")
                || spec.name == "__kk_kconstructor_create" {
                continue
            }
            var positions: [Int] = []
            var abiIndex = 0
            var kirIndex = 0
            while abiIndex < spec.parameters.count {
                let parameter = spec.parameters[abiIndex]
                let name = parameter.name.lowercased()
                if name.contains("fnptr") || name == "functionraw" || name == "bodyraw" || name.hasSuffix("fn") {
                    positions.append(kirIndex)
                }
                if abiIndex + 3 < spec.parameters.count,
                   name.hasSuffix("data")
                {
                    let prefix = String(name.dropLast("data".count))
                    let lengthName = spec.parameters[abiIndex + 1].name.lowercased()
                    let byteCountName = spec.parameters[abiIndex + 2].name.lowercased()
                    let hashName = spec.parameters[abiIndex + 3].name.lowercased()
                    if lengthName == "\(prefix)length",
                       byteCountName == "\(prefix)bytecount",
                       hashName == "\(prefix)hash"
                    {
                        kirIndex += 1
                        abiIndex += 4
                        continue
                    }
                }
                kirIndex += 1
                abiIndex += 1
            }
            if !positions.isEmpty {
                rows.append((spec.name, positions))
            }
        }
        return rows
    }()

    private static func runtimeCallbackArgumentPositionsByCallee(
        interner: StringInterner
    ) -> [InternedString: [Int]] {
        var positionsByCallee: [InternedString: [Int]] = [:]
        for row in runtimeCallbackArgumentPositionRows {
            positionsByCallee[interner.intern(row.name)] = row.positions
        }
        return positionsByCallee
    }

    func emitLLVMIR(outputPath: String) throws {
        let built = try withSubPhaseTiming("emit", timer: phaseTimer) {
            try buildModule()
        }
        defer { disposeBuiltModule(built) }

        let triple = targetTripleString()
        try CodegenCriticalSection.withLinuxLLVMProcessLock(target: target) {
            bindings.setTarget(built.module, triple: triple)

            if optLevel != .O0 {
                let targetMachine = try withSubPhaseTiming("initTarget", timer: phaseTimer) {
                    try configuredTargetMachine(for: built.module)
                }
                defer { bindings.disposeTargetMachine(targetMachine) }
                try withSubPhaseTiming("opt", timer: phaseTimer) {
                    if let error = bindings.optimizeModule(built.module, targetMachine: targetMachine, optLevel: optLevel) {
                        throw LLVMBackendError.nativeEmissionFailed(error)
                    }
                }
            }

            try withSubPhaseTiming("write", timer: phaseTimer) {
                guard let llvmIR = bindings.printModule(built.module) else {
                    throw LLVMBackendError.nativeEmissionFailed("LLVMPrintModuleToString returned null")
                }
                do {
                    try llvmIR.write(to: URL(fileURLWithPath: outputPath), atomically: true, encoding: .utf8)
                } catch {
                    throw LLVMBackendError.nativeEmissionFailed("failed to write LLVM IR to '\(outputPath)'")
                }
            }
        }
    }

    // Opt in with -Xfrontend time-phases -Xfrontend time-llvm-lock.
    func makeLinuxLLVMProcessLockProfile() -> LinuxLLVMProcessLockProfile? {
        guard profileLinuxLLVMProcessLock, phaseTimer != nil, target.os.hasPrefix("linux") else { return nil }
        return LinuxLLVMProcessLockProfile()
    }

    func reportLinuxLLVMProcessLockProfile(
        _ profile: LinuxLLVMProcessLockProfile, logicalWorkers: Int, objectPartitions: Int
    ) {
        func escaped(_ value: String) -> String {
            value.addingPercentEncoding(
                withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._/"))
            ) ?? "unavailable"
        }
        // The loaded path is provenance, not a content digest. Paired
        // benchmarks must also pin the actual LLVM library bytes.
        profile.report(identity: [
            "target=\(escaped(targetTripleString()))", "llvmPath=\(escaped(bindings.libraryPath))",
            "configuredJobs=\(parallelJobs)", "logicalWorkers=\(logicalWorkers)",
            "objectPartitions=\(objectPartitions)", "partitionInstructions=\(maxInstructionsPerObjectPartition)",
        ].joined(separator: "\t"))
    }

    func emitObject(
        outputPath: String, bitcodeOutputPath: String? = nil,
        reportLibraryRawSymbols: ((Set<SymbolID>?) -> Void)? = nil,
        providerABI: NativeProviderABIRecorder? = nil
    ) throws {
        let built = try withSubPhaseTiming("emit", timer: phaseTimer) {
            try buildModule(reportLibraryRawSymbols: reportLibraryRawSymbols)
        }
        defer { disposeBuiltModule(built) }

        let lockProfile = makeLinuxLLVMProcessLockProfile()
        defer {
            if let lockProfile {
                reportLinuxLLVMProcessLockProfile(lockProfile, logicalWorkers: 1, objectPartitions: 1)
            }
        }
        try CodegenCriticalSection.withLinuxLLVMProcessLock(
            target: target, profile: lockProfile, label: "serial\tworker=0\tpartition=0\topt=\(optLevel.rawValue)"
        ) {
            let targetMachine = try withSubPhaseTiming("initTarget", timer: phaseTimer) {
                try configuredTargetMachine(for: built.module)
            }
            defer { bindings.disposeTargetMachine(targetMachine) }

            try withSubPhaseTiming("opt", timer: phaseTimer) {
                if let error = bindings.optimizeModule(built.module, targetMachine: targetMachine, optLevel: optLevel) {
                    throw LLVMBackendError.nativeEmissionFailed(error)
                }
            }
            providerABI?.record(module: built.module, bindings: bindings, outputPath: outputPath)
            if let bitcodeOutputPath {
                try withSubPhaseTiming("writeBitcode", timer: phaseTimer) {
                    if let errorMessage = bindings.writeBitcode(built.module, to: bitcodeOutputPath) {
                        throw LLVMBackendError.nativeEmissionFailed(errorMessage)
                    }
                }
            }
            try withSubPhaseTiming("write", timer: phaseTimer) {
                if let errorMessage = bindings.emitObject(targetMachine: targetMachine, module: built.module, outputPath: outputPath) {
                    throw LLVMBackendError.nativeEmissionFailed(errorMessage)
                }
            }
        }
    }

    func configuredTargetMachine(
        for llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        optLevel moduleOptLevel: OptimizationLevel? = nil
    ) throws -> LLVMCAPIBindings.LLVMTargetMachineRef {
        let triple = targetTripleString()
        bindings.setTarget(llvmModule, triple: triple)

        guard let targetMachine = bindings.createTargetMachine(triple: triple, optLevel: moduleOptLevel ?? optLevel) else {
            throw LLVMBackendError.nativeEmissionFailed(
                "failed to create LLVM target machine for '\(triple)' (the loaded LLVM may lack this backend)"
            )
        }
        guard bindings.applyTargetMachine(targetMachine, to: llvmModule) else {
            bindings.disposeTargetMachine(targetMachine)
            throw LLVMBackendError.nativeEmissionFailed("failed to apply target data layout")
        }
        return targetMachine
    }

    fileprivate func stableGlobalSlotName(for symbol: SymbolID) -> String {
        Self.stableGlobalSlotName(for: symbol, symbols: symbols, interner: interner)
    }

    static func requiredImportedSlotName(
        for symbol: SymbolID, symbols: SymbolTable, interner: StringInterner
    ) -> String? {
        guard shouldEmitImportedGlobalReference(for: symbol, symbols: symbols),
              !shouldUseWeakImportedGlobalReference(for: symbol, symbols: symbols),
              symbols.symbol(symbol)?.fqName.isEmpty == false else { return nil }
        return stableGlobalSlotName(for: symbol, symbols: symbols, interner: interner)
    }

    private static func stableGlobalSlotName(
        for symbol: SymbolID, symbols: SymbolTable?, interner: StringInterner
    ) -> String {
        if let sym = symbols?.symbol(symbol) {
            let fqn = sym.fqName.compactMap { interner.resolve($0) }.joined(separator: ".")
            if !fqn.isEmpty {
                let sanitized = fqn.map { c in
                    c.isLetter || c.isNumber || c == "_" ? String(c) : "_"
                }.joined()
                if sym.visibility == .private,
                   !sym.flags.contains(.importedLibrary),
                   let symbols,
                   symbols.lookupAll(fqName: sym.fqName).contains(where: { candidate in
                       candidate != symbol && symbols.symbol(candidate)?.kind == sym.kind
                   }) {
                    return "kk_global_root_slot_\(sanitized)_private_\(symbol.rawValue)"
                }
                return "kk_global_root_slot_\(sanitized)"
            }
        }
        return "kk_global_root_slot_\(max(0, Int(symbol.rawValue)))"
    }

    private static func shouldEmitImportedGlobalReference(for symbol: SymbolID, symbols: SymbolTable?) -> Bool {
        guard let sym = symbols?.symbol(symbol),
              sym.flags.contains(.importedLibrary)
        else {
            return false
        }
        switch sym.kind {
        case .property, .field, .backingField:
            return true
        case .object:
            if let parentID = symbols?.parentSymbol(for: symbol),
               symbols?.companionObjectSymbol(for: parentID) == symbol {
                return symbols?.companionObjectInitializerSymbol(for: parentID) != nil
            }
            if symbols?.objectInitializerSymbol(for: symbol) == nil,
               symbols?.externalLinkName(for: symbol)?.isEmpty != false,
               symbols?.nominalLayout(for: symbol)?.instanceFieldCount == 0 {
                return false
            }
            return true
        case .class, .interface, .enumClass, .annotationClass, .typeAlias,
             .function, .constructor, .typeParameter, .valueParameter,
             .local, .label, .package:
            return false
        }
    }

    private static func shouldUseWeakImportedGlobalReference(for symbol: SymbolID, symbols: SymbolTable?) -> Bool {
        guard let symbols else { return false }
        return Self.shouldUseWeakImportedObjectGlobalReference(for: symbol, symbols: symbols)
            || Self.shouldUseWeakImportedEnumEntryGlobalReference(for: symbol, symbols: symbols)
    }

    static func shouldUseWeakImportedEnumEntryGlobalReference(
        for symbol: SymbolID,
        symbols: SymbolTable
    ) -> Bool {
        guard let sym = symbols.symbol(symbol),
              sym.kind == .field,
              sym.flags.contains(.importedLibrary),
              let parentID = symbols.parentSymbol(for: symbol),
              symbols.symbol(parentID)?.kind == .enumClass
        else {
            return false
        }
        return symbols.enumStaticInitSymbol(for: parentID) == nil
    }

    static func shouldUseWeakImportedObjectGlobalReference(
        for symbol: SymbolID,
        symbols: SymbolTable
    ) -> Bool {
        guard let sym = symbols.symbol(symbol), sym.kind == .object else {
            return false
        }
        if let parentID = symbols.parentSymbol(for: symbol),
           symbols.companionObjectSymbol(for: parentID) == symbol
        {
            return symbols.companionObjectInitializerSymbol(for: parentID) == nil
        }
        return symbols.objectInitializerSymbol(for: symbol) == nil
    }

    func hasNativeThreadLocalAnnotation(_ symbol: SymbolID) -> Bool {
        symbols?.annotations(for: symbol).contains {
            KnownCompilerAnnotation.nativeThreadLocal.matches($0.annotationFQName)
        } == true
    }

    static func collectReferenceInventory(
        module: KIRModule
    ) -> (importedGlobals: Set<SymbolID>, hasExternalAddress: Bool) {
        var referencedSymbols: Set<SymbolID> = []
        var hasExternalAddress = false
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration else {
                continue
            }
            for instruction in function.body {
                switch instruction {
                case let .loadGlobal(_, symbol), let .storeGlobal(_, symbol):
                    referencedSymbols.insert(symbol)
                case let .constValue(_, .symbolRef(symbol)):
                    referencedSymbols.insert(symbol)
                case .constValue(_, .externSymbolAddress):
                    hasExternalAddress = true
                default:
                    break
                }
            }
        }
        for expr in module.arena.expressions {
            switch expr {
            case let .symbolRef(symbol):
                referencedSymbols.insert(symbol)
            case .externSymbolAddress:
                hasExternalAddress = true
            default:
                break
            }
        }
        return (referencedSymbols, hasExternalAddress)
    }

    /// LLVM globals must be created separately in each context, but their
    /// names and deterministic declaration order are shared immutable input.
    /// Construct this only after the parallel-emission eligibility check has
    /// excluded lazy symbol materialization.
    struct GlobalDeclarationPlan {
        let declarations: [(slotName: String, global: KIRGlobal)]
        /// Already eligible for imported/weak declaration. Only the immutable
        /// no-lazy planner may construct these rows.
        let importedReferences: [(slotName: String, symbol: SymbolID)]

        fileprivate init(
            declarations: [(slotName: String, global: KIRGlobal)],
            importedReferences: [(slotName: String, symbol: SymbolID)]
        ) {
            self.declarations = declarations
            self.importedReferences = importedReferences
        }
    }

    func makeGlobalDeclarationPlan() -> GlobalDeclarationPlan {
        precondition(symbols?.hasLazySymbolMaterialization != true)
        return GlobalDeclarationPlan(
            declarations: sortedGlobalDeclarations(),
            importedReferences: sortedImportedGlobalReferences(onlyEligible: true)
        )
    }

    private func setImportedGlobalLinkage(
        _ llvmGlobal: LLVMCAPIBindings.LLVMValueRef,
        for symbol: SymbolID, int64Type: LLVMCAPIBindings.LLVMTypeRef
    ) {
        if Self.shouldUseWeakImportedGlobalReference(for: symbol, symbols: symbols) {
            bindings.setWeakAnyLinkage(llvmGlobal)
            if let zero = bindings.constInt(int64Type, value: 0) {
                bindings.setInitializer(llvmGlobal, value: zero)
            }
        } else {
            bindings.setExternalLinkage(llvmGlobal)
        }
    }

    private func isEligibleImportedGlobalReference(_ symbol: SymbolID) -> Bool {
        Self.shouldEmitImportedGlobalReference(for: symbol, symbols: symbols)
            || Self.shouldUseWeakImportedGlobalReference(for: symbol, symbols: symbols)
    }

    private func sortedImportedGlobalReferences(onlyEligible: Bool = false) -> [(slotName: String, symbol: SymbolID)] {
        importedGlobalReferenceCandidates
            .compactMap { symbol -> (slotName: String, symbol: SymbolID)? in
                guard !onlyEligible || isEligibleImportedGlobalReference(symbol) else { return nil }
                return (slotName: stableGlobalSlotName(for: symbol), symbol: symbol)
            }
            .sorted { $0.slotName < $1.slotName }
    }

    func ensureImportedGlobalReferences(
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        emitDefinitions: Bool,
        globalVariables: inout [SymbolID: LLVMCAPIBindings.LLVMValueRef]
    ) {
        ensureImportedGlobalReferences(
            llvmModule: llvmModule, int64Type: int64Type, emitDefinitions: emitDefinitions,
            globalVariables: &globalVariables, plan: nil
        )
    }

    func ensureImportedGlobalReferences(
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        emitDefinitions: Bool,
        globalVariables: inout [SymbolID: LLVMCAPIBindings.LLVMValueRef],
        plan: GlobalDeclarationPlan?
    ) {
        let sortedReferencedSymbols = plan?.importedReferences ?? sortedImportedGlobalReferences()
        for (slotName, symbol) in sortedReferencedSymbols {
            guard globalVariables[symbol] == nil,
                  plan != nil || isEligibleImportedGlobalReference(symbol)
            else {
                continue
            }
            if let llvmGlobal = bindings.addGlobal(module: llvmModule, type: int64Type, name: slotName) {
                if hasNativeThreadLocalAnnotation(symbol) {
                    bindings.setThreadLocal(llvmGlobal)
                }
                if emitDefinitions {
                    setImportedGlobalLinkage(llvmGlobal, for: symbol, int64Type: int64Type)
                }
                globalVariables[symbol] = llvmGlobal
            }
        }
    }

    typealias BuiltModule = (
        context: LLVMCAPIBindings.LLVMContextRef,
        module: LLVMCAPIBindings.LLVMModuleRef,
        ownsContext: Bool
    )

    private func disposeBuiltModule(_ built: BuiltModule) {
        bindings.disposeModule(built.module)
        if built.ownsContext {
            bindings.disposeContext(built.context)
        }
    }

    func buildModule(reportLibraryRawSymbols: ((Set<SymbolID>?) -> Void)? = nil) throws -> BuiltModule {
        let usesReusableContext = reusableContext != nil
        guard let context = reusableContext ?? bindings.createContext() else {
            throw LLVMBackendError.nativeEmissionFailed("LLVMContextCreate returned null")
        }
        guard let llvmModule = bindings.createModule(name: "kswiftk_module", context: context) else {
            if !usesReusableContext { bindings.disposeContext(context) }
            throw LLVMBackendError.nativeEmissionFailed("LLVMModuleCreateWithNameInContext returned null")
        }

        let built: BuiltModule = (context: context, module: llvmModule, ownsContext: !usesReusableContext)
        do {
            guard let int64Type = bindings.int64Type(context: context) else {
                throw LLVMBackendError.nativeEmissionFailed("LLVMInt64TypeInContext returned null")
            }
            guard let outThrownPointerType = bindings.pointerType(int64Type, addressSpace: 0) else {
                throw LLVMBackendError.nativeEmissionFailed("LLVMPointerType returned null")
            }
            let typeLowering = makeLLVMTypeLowering(context: context, int64Type: int64Type)
            let runtimeCallbackRawABISymbols = Self.collectRuntimeCallbackRawABISymbols(
                module: module, interner: interner, symbols: symbols, phaseTimer: phaseTimer,
                reportLibraryRawSymbols: reportLibraryRawSymbols
            )

            var llvmGlobalVariables = declareGlobals(
                llvmModule: llvmModule,
                int64Type: int64Type,
                emitDefinitions: true
            )

            ensureImportedGlobalReferences(
                llvmModule: llvmModule,
                int64Type: int64Type,
                emitDefinitions: true,
                globalVariables: &llvmGlobalVariables
            )

            let arenaOrderedNames = emittableFunctionNames()
            let declared = try declareFunctions(
                llvmModule: llvmModule,
                int64Type: int64Type,
                outThrownPointerType: outThrownPointerType,
                typeLowering: typeLowering,
                runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
                arenaOrderedNames: arenaOrderedNames
            )

            let diContext: DebugInfoContext? = (debugInfo && bindings.debugLocationAvailable)
                ? createDebugInfoContext(
                    llvmModule: llvmModule,
                    context: context,
                    internalFunctions: declared.internalFunctions
                )
                : nil

            do {
                if canEmitMergedFunctionBodiesInParallel(emittableCount: declared.emittableFunctions.count) {
                    try emitFunctionBodiesInParallel(
                        emittableFunctions: declared.emittableFunctions,
                        arenaOrderedNames: arenaOrderedNames,
                        runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
                        into: llvmModule,
                        context: context
                    )
                } else {
                    let nameCounter = GeneratedNameCounter()
                    for (function, _) in declared.emittableFunctions {
                        guard let llvmFunction = declared.internalFunctions[function.symbol] else { continue }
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
                            internalFunctions: .eager(declared.internalFunctions),
                            internalSignatures: declared.internalSignatures,
                            internalFunctionsByLookupKey: declared.internalFunctionsByLookupKey,
                            globalVariables: llvmGlobalVariables,
                            runtimeCallbackRawReturnSymbols: runtimeCallbackRawABISymbols,
                            usesRuntimeCallbackRawABI: usesRuntimeCallbackRawABI,
                            returnsRawStringRuntimeCallback: returnsRawStringRuntimeCallback,
                            nameCounter: nameCounter,
                            diContext: diContext
                        ).emitBody()
                    }
                }
            } catch {
                if let diContext {
                    bindings.disposeDIBuilder(diContext.diBuilder)
                }
                throw error
            }

            if let diContext {
                finalizeDebugInfo(
                    diContext: diContext,
                    llvmModule: llvmModule,
                    context: context
                )
            }

            PhaseTimer.measureSubPhase("IR/reflection globals", timer: phaseTimer) {
                RuntimeReflectionMetadataEmitter.emitGlobals(
                    records: reflectionMetadataRecords,
                    bindings: bindings,
                    module: llvmModule,
                    context: context,
                    int64Type: int64Type,
                    symbolPrefix: reflectionMetadataSymbolPrefix
                )
            }
        } catch {
            disposeBuiltModule(built)
            throw error
        }

        return built
    }

    func declareGlobals(
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        emitDefinitions: Bool,
        definitionsUsedOnlyByOtherObjects: Bool = false
    ) -> [SymbolID: LLVMCAPIBindings.LLVMValueRef] {
        declareGlobals(
            llvmModule: llvmModule, int64Type: int64Type, emitDefinitions: emitDefinitions,
            definitionsUsedOnlyByOtherObjects: definitionsUsedOnlyByOtherObjects, plan: nil
        )
    }

    private func sortedGlobalDeclarations() -> [(slotName: String, global: KIRGlobal)] {
        module.arena.declarations.compactMap { decl -> (slotName: String, global: KIRGlobal)? in
            guard case let .global(global) = decl else { return nil }
            return (stableGlobalSlotName(for: global.symbol), global)
        }.sorted { lhs, rhs in
            if lhs.slotName != rhs.slotName { return lhs.slotName < rhs.slotName }
            return lhs.global.symbol.rawValue < rhs.global.symbol.rawValue
        }
    }

    func declareGlobals(
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        emitDefinitions: Bool,
        definitionsUsedOnlyByOtherObjects: Bool = false,
        plan: GlobalDeclarationPlan?
    ) -> [SymbolID: LLVMCAPIBindings.LLVMValueRef] {
        var llvmGlobalVariables: [SymbolID: LLVMCAPIBindings.LLVMValueRef] = [:]
        let globalDecls = plan?.declarations ?? sortedGlobalDeclarations()
        for (slotName, global) in globalDecls {
            // A planned secondary module declares references only. Keep
            // the original status read for definitions and unplanned paths.
            let isImported = (plan == nil || emitDefinitions)
                && symbols?.symbol(global.symbol)?.flags.contains(.importedLibrary) == true
                && symbols?.isKlibDefinedGlobal(global.symbol) != true
            if let llvmGlobal = bindings.addGlobal(module: llvmModule, type: int64Type, name: slotName) {
                if global.isThreadLocal {
                    bindings.setThreadLocal(llvmGlobal)
                }
                if emitDefinitions {
                    if isImported {
                        setImportedGlobalLinkage(llvmGlobal, for: global.symbol, int64Type: int64Type)
                    } else {
                        if definitionsUsedOnlyByOtherObjects {
                            bindings.setWeakODRLinkage(llvmGlobal)
                        } else {
                            bindings.setLinkOnceODRLinkage(llvmGlobal)
                        }
                        if let zero = bindings.constInt(int64Type, value: 0) {
                            bindings.setInitializer(llvmGlobal, value: zero)
                        }
                    }
                }
                llvmGlobalVariables[global.symbol] = llvmGlobal
            }
        }
        return llvmGlobalVariables
    }

    struct DeclaredFunctions {
        var internalFunctions: [SymbolID: LLVMFunction] = [:]
        var internalSignatures: [SymbolID: (parameters: [TypeID], returnType: TypeID)] = [:]
        var internalFunctionsByLookupKey: [FunctionLookupKey: [KIRFunction]] = [:]
        var emittableFunctions: [(KIRFunction, String)] = []
    }

    func emittableFunctionNames() -> [(KIRFunction, String)] {
        module.arena.declarations.compactMap { declaration in
            guard case let .function(function) = declaration,
                  !function.isInlineOnly
            else {
                return nil
            }
            return (function, CodegenSymbolSupport.cFunctionSymbol(
                for: function,
                interner: interner,
                moduleName: moduleName,
                symbols: symbols,
                fileFacadeNamesByFileID: fileFacadeNamesByFileID
            ))
        }
    }

    func declareFunction(
        _ function: KIRFunction,
        linkName functionName: String,
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        outThrownPointerType: LLVMCAPIBindings.LLVMTypeRef,
        typeLowering: LLVMTypeLowering?,
        runtimeCallbackRawABISymbols: Set<SymbolID>,
        isDefinedHere: Bool
    ) throws -> LLVMFunction {
        let usesRuntimeCallbackRawABI = runtimeCallbackRawABISymbols.contains(function.symbol)
        var parameterTypes = function.params.map {
            if usesRuntimeCallbackRawABI {
                return int64Type
            }
            return loweredLLVMType(
                for: $0.type,
                lowering: typeLowering,
                defaultType: int64Type
            )
        }
        parameterTypes.append(outThrownPointerType)
        let returnsRawStringRuntimeCallback = usesRuntimeCallbackRawABI
            && isStringAggregateType(
                function.returnType,
                typeSystem: typeSystem,
                hasStringLowering: typeLowering != nil
            )
        let returnType = if returnsRawStringRuntimeCallback {
            int64Type
        } else {
            loweredLLVMType(
                for: function.returnType,
                lowering: typeLowering,
                defaultType: int64Type
            )
        }

        guard let functionType = bindings.functionType(returnType: returnType, parameters: parameterTypes, isVarArg: false),
              let functionValue = bindings.addFunction(module: llvmModule, name: functionName, functionType: functionType)
        else {
            throw LLVMBackendError.nativeEmissionFailed("failed to declare function '\(functionName)'")
        }
        if isDefinedHere && linkOnceODRSymbols.contains(function.symbol) {
            bindings.setLinkOnceODRLinkage(functionValue)
        }
        return LLVMFunction(value: functionValue, type: functionType)
    }

    func declareFunctions(
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        outThrownPointerType: LLVMCAPIBindings.LLVMTypeRef,
        typeLowering: LLVMTypeLowering?,
        runtimeCallbackRawABISymbols: Set<SymbolID>,
        definedSymbols: Set<SymbolID>? = nil,
        arenaOrderedNames: [(KIRFunction, String)]? = nil
    ) throws -> DeclaredFunctions {
        var declared = DeclaredFunctions()

        declared.emittableFunctions = arenaOrderedNames ?? emittableFunctionNames()
        for (function, functionName) in declared.emittableFunctions {
            declared.internalFunctions[function.symbol] = try declareFunction(
                function, linkName: functionName, llvmModule: llvmModule,
                int64Type: int64Type, outThrownPointerType: outThrownPointerType,
                typeLowering: typeLowering, runtimeCallbackRawABISymbols: runtimeCallbackRawABISymbols,
                isDefinedHere: definedSymbols?.contains(function.symbol) ?? true
            )
            declared.internalSignatures[function.symbol] = (function.params.map(\.type), function.returnType)
            let functionLookupKey = FunctionLookupKey(name: interner.resolve(function.name), parameterCount: function.params.count)
            let cSymbolLookupKey = FunctionLookupKey(name: functionName, parameterCount: function.params.count)
            declared.internalFunctionsByLookupKey[functionLookupKey, default: []].append(function)
            declared.internalFunctionsByLookupKey[cSymbolLookupKey, default: []].append(function)
        }

        declared.emittableFunctions.sort { $0.1 < $1.1 }
        return declared
    }

    func createDebugInfoContext(
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        context _: LLVMCAPIBindings.LLVMContextRef,
        internalFunctions: [SymbolID: LLVMFunction]
    ) -> DebugInfoContext? {
        guard bindings.debugInfoAvailable else {
            return nil
        }

        guard let diBuilder = bindings.createDIBuilder(module: llvmModule) else {
            return nil
        }

        let primaryFilename: String
        let primaryDirectory: String
        if let sourceManager, sourceManager.fileCount > 0 {
            let firstFileID = FileID(rawValue: 0)
            let fullPath = sourceManager.path(of: firstFileID)
            let url = URL(fileURLWithPath: fullPath)
            primaryFilename = url.lastPathComponent
            let directoryPath = url.deletingLastPathComponent().path
            primaryDirectory = directoryPath.isEmpty ? "." : directoryPath
        } else {
            primaryFilename = "kswiftk_module.kt"
            primaryDirectory = "."
        }

        guard let diFile = bindings.diBuilderCreateFile(
            diBuilder,
            filename: primaryFilename,
            directory: primaryDirectory
        ) else {
            bindings.disposeDIBuilder(diBuilder)
            return nil
        }

        let isOptimized = optLevel != .O0
        guard bindings.diBuilderCreateCompileUnit(
            diBuilder,
            lang: Self.dwarfLangC99,
            file: diFile,
            producer: "kswiftk",
            isOptimized: isOptimized
        ) != nil else {
            bindings.disposeDIBuilder(diBuilder)
            return nil
        }

        let subroutineType = bindings.diBuilderCreateSubroutineType(
            diBuilder,
            file: diFile,
            parameterTypes: []
        )

        let diFiles = buildDIFiles(diBuilder: diBuilder, defaultFile: diFile)
        let (debugFunctions, sourceLocationPlans) = buildSourceLocationPlans(
            internalFunctions: internalFunctions,
            debugFileIDs: Set(diFiles.keys)
        )
        let int64DIType = bindings.diBuilderCreateBasicType(
            diBuilder, name: "Int", sizeInBits: 64, encoding: Self.dwarfATESigned
        )
        let subprograms = buildSubprograms(
            diBuilder: diBuilder, diFile: diFile, diFiles: diFiles,
            sourceLocationPlans: sourceLocationPlans,
            subroutineType: subroutineType, isOptimized: isOptimized,
            functions: debugFunctions, internalFunctions: internalFunctions
        )

        return DebugInfoContext(
            diBuilder: diBuilder,
            file: diFile,
            subprograms: subprograms,
            diFiles: diFiles,
            sourceLocationPlans: sourceLocationPlans,
            int64DIType: int64DIType
        )
    }

    private func buildDIFiles(
        diBuilder: LLVMCAPIBindings.LLVMDIBuilderRef,
        defaultFile _: LLVMCAPIBindings.LLVMMetadataRef
    ) -> [FileID: LLVMCAPIBindings.LLVMMetadataRef] {
        var diFiles: [FileID: LLVMCAPIBindings.LLVMMetadataRef] = [:]
        guard let sourceManager else { return diFiles }
        for fileID in sourceManager.fileIDs() {
            let fullPath = sourceManager.path(of: fileID)
            let url = URL(fileURLWithPath: fullPath)
            let fname = url.lastPathComponent
            let dir = url.deletingLastPathComponent().path
            if let f = bindings.diBuilderCreateFile(diBuilder, filename: fname, directory: dir) {
                diFiles[fileID] = f
            }
        }
        return diFiles
    }

    private func buildSubprograms(
        diBuilder: LLVMCAPIBindings.LLVMDIBuilderRef,
        diFile: LLVMCAPIBindings.LLVMMetadataRef,
        diFiles: [FileID: LLVMCAPIBindings.LLVMMetadataRef],
        sourceLocationPlans: [SymbolID: LeanNativeSourceLocationPlanner.Plan],
        subroutineType: LLVMCAPIBindings.LLVMMetadataRef?,
        isOptimized: Bool,
        functions: [KIRFunction],
        internalFunctions: [SymbolID: LLVMFunction]
    ) -> [SymbolID: LLVMCAPIBindings.LLVMMetadataRef] {
        var subprograms: [SymbolID: LLVMCAPIBindings.LLVMMetadataRef] = [:]
        let orderedFunctions = functions.map { function -> (name: String, function: KIRFunction) in
            let name = CodegenSymbolSupport.cFunctionSymbol(
                for: function,
                interner: interner,
                moduleName: moduleName,
                symbols: symbols,
                fileFacadeNamesByFileID: fileFacadeNamesByFileID
            )
            return (name, function)
        }.sorted { lhs, rhs in
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.function.symbol.rawValue < rhs.function.symbol.rawValue
        }
        for (functionName, function) in orderedFunctions {
            guard let llvmFunction = internalFunctions[function.symbol],
                  let sourcePlan = sourceLocationPlans[function.symbol]
            else { continue }
            var lineNo: UInt32 = 0
            var funcDIFile = diFile
            if sourcePlan.functionPosition == .function,
               let sourceRange = function.sourceRange,
               let sourceManager
            {
                let lc = sourceManager.lineColumn(of: sourceRange.start)
                lineNo = UInt32(lc.line)
            }
            if sourcePlan.functionFile == .function,
               let fileID = function.sourceRange?.start.file,
               let perFileDI = diFiles[fileID]
            {
                funcDIFile = perFileDI
            }
            guard let subprogram = bindings.diBuilderCreateFunction(
                diBuilder, scope: funcDIFile,
                name: interner.resolve(function.name), linkageName: functionName,
                file: funcDIFile, lineNo: lineNo, type: subroutineType,
                isLocalToUnit: false, isDefinition: true, scopeLine: lineNo, isOptimized: isOptimized
            ) else { continue }
            bindings.setSubprogram(llvmFunction.value, subprogram: subprogram)
            subprograms[function.symbol] = subprogram
        }
        return subprograms
    }

    private func buildSourceLocationPlans(
        internalFunctions: [SymbolID: LLVMFunction],
        debugFileIDs: Set<FileID>
    ) -> (functions: [KIRFunction], plans: [SymbolID: LeanNativeSourceLocationPlanner.Plan]) {
        var functions: [KIRFunction] = []
        var plans: [SymbolID: LeanNativeSourceLocationPlanner.Plan] = [:]
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration,
                  internalFunctions[function.symbol] != nil
            else {
                continue
            }
            // Keep arena order for planning and subsequent name rendering, including
            // duplicate symbols (their source-location plan is still last-wins).
            functions.append(function)
            plans[function.symbol] = LeanNativeSourceLocationPlanner.plan(
                functionRange: function.sourceRange,
                instructionRanges: function.instructionLocations,
                bodyCount: function.body.count,
                sourceManagerAvailable: sourceManager != nil,
                debugFileIDs: debugFileIDs
            )
        }
        return (functions, plans)
    }

    func finalizeDebugInfo(
        diContext: DebugInfoContext,
        llvmModule: LLVMCAPIBindings.LLVMModuleRef,
        context: LLVMCAPIBindings.LLVMContextRef
    ) {
        bindings.finalizeDIBuilder(diContext.diBuilder)
        bindings.disposeDIBuilder(diContext.diBuilder)

        func addVersionFlag(_ key: String, version: UInt64) {
            if let int32Type = bindings.int32Type(context: context),
               let flagConst = bindings.constInt(int32Type, value: version),
               let flagMD = bindings.valueAsMetadata(flagConst)
            {
                bindings.addModuleFlag(llvmModule, behavior: 1, key: key, value: flagMD)
            }
        }

        addVersionFlag("Debug Info Version", version: 3)
        addVersionFlag("Dwarf Version", version: 5)
    }

    func targetTripleString() -> String {
        CodegenRuntimeSupport.targetTripleString(target)
    }
}
