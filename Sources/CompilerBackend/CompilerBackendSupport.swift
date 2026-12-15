import CompilerCore
import Foundation

#if canImport(Darwin)
import Darwin
import MachO
#elseif canImport(Glibc)
import Glibc
#endif

enum CodegenRuntimeSupport {
    static func targetTripleString(_ target: TargetTriple) -> String {
        if let osVersion = target.osVersion, !osVersion.isEmpty {
            return "\(target.arch)-\(target.vendor)-\(target.os)\(osVersion)"
        }
        return "\(target.arch)-\(target.vendor)-\(target.os)"
    }

    static func stableFNV1a64Hex(_ value: String) -> String {
        // Generated identifiers and runtime lock/file names retain their historical minimal-width format.
        StableFNV1a64.hex(value, zeroPadded: false)
    }
}

enum DiffLoadedLibraries {
    static func current(excluding executable: String) -> [(String, String)]? {
        let paths: [String]
        #if canImport(Darwin)
        paths = (0..<_dyld_image_count()).compactMap { index in
            _dyld_get_image_name(index).map { String(cString: $0) }
        }
        #elseif os(Linux)
        guard let maps = readToEndOfFile("/proc/self/maps") else { return nil }
        paths = linuxMappedPaths(maps)
        #else
        return nil
        #endif
        let excluded = URL(fileURLWithPath: executable).resolvingSymlinksInPath().path
        var unique: Set<String> = []
        for path in paths {
            guard path.hasPrefix("/") else { return nil }
            guard !path.hasSuffix(" (deleted)") else { return nil }
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if resolved == excluded { continue }
            #if canImport(Darwin)
            if isSystemLibrary(resolved) { continue }
            #endif
            unique.insert(resolved)
        }
        var identities: [(String, String)] = []
        for path in unique.sorted() {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: [.mappedIfSafe]) else {
                return nil
            }
            identities.append((path, FileFingerprint.compute(for: path, contents: data).contentHash))
        }
        return identities
    }

    static func isSystemLibrary(_ path: String) -> Bool {
        path.hasPrefix("/System/") || path.hasPrefix("/usr/lib/") || path.hasPrefix("/lib/") || path.hasPrefix("/lib64/")
    }

    #if os(Linux)
    // procfs reports size 0 and returns short reads, and Foundation in Swift 6.3 stops at the first short read.
    private static func readToEndOfFile(_ path: String) -> String? {
        let descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = chunk.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            bytes.append(contentsOf: chunk[0 ..< count])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
    #endif

    static func linuxMappedPaths(_ maps: String) -> [String] {
        requireLeanResult(linuxMappedPathsWithLean(maps))
    }
}

enum InlineMetadataDependencies {
    static func collect(module: KIRModule, sema: SemaModule) -> Set<SymbolID> {
        var roots: [SymbolID] = []
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration, function.isInline else { continue }
            let body = module.inlineBodiesBeforeFinallyLowering[function.symbol]
                ?? module.inlineBodiesBeforeCoroutineLowering[function.symbol]
                ?? function.body
            for instruction in body {
                switch instruction {
                case let .call(symbol?, _, _, _, _, _, _, _),
                     let .virtualCall(symbol?, _, _, _, _, _, _, _),
                     let .loadGlobal(_, symbol), let .storeGlobal(_, symbol),
                     let .constValue(_, .symbolRef(symbol)):
                    roots.append(symbol)
                default:
                    break
                }
            }
        }

        return collectInlineMetadataDependenciesWithLean(roots: roots) { node in
            switch node {
            case let .symbol(symbol):
                symbolDependencies(symbol, sema: sema)
            case let .type(type):
                typeDependencies(type, sema: sema)
            }
        }
    }

    private static func symbolDependencies(_ symbol: SymbolID, sema: SemaModule) -> [InlineMetadataDependencyNode] {
        guard sema.symbols.symbol(symbol) != nil else { return [] }
        var dependencies: [InlineMetadataDependencyNode] = []
        if let parent = sema.symbols.parentSymbol(for: symbol) {
            dependencies.append(.symbol(parent))
        }
        if let signature = sema.symbols.functionSignature(for: symbol) {
            dependencies += signature.parameterTypes.map(InlineMetadataDependencyNode.type)
            dependencies.append(.type(signature.returnType))
            dependencies += signature.contextReceiverTypes.map(InlineMetadataDependencyNode.type)
            dependencies += signature.typeParameterUpperBoundsList.joined().map(InlineMetadataDependencyNode.type)
            if let receiver = signature.receiverType { dependencies.append(.type(receiver)) }
            dependencies += signature.typeParameterSymbols.map(InlineMetadataDependencyNode.symbol)
        }
        if let type = sema.symbols.propertyType(for: symbol) { dependencies.append(.type(type)) }
        if let type = sema.symbols.valueClassUnderlyingType(for: symbol) { dependencies.append(.type(type)) }
        for parent in sema.symbols.directSupertypes(for: symbol) {
            dependencies.append(.symbol(parent))
            dependencies += argumentDependencies(sema.types.nominalSupertypeTypeArgs(for: symbol, supertype: parent))
        }
        for parameter in sema.types.nominalTypeParameterSymbols(for: symbol) {
            dependencies.append(.symbol(parameter))
            dependencies += sema.symbols.typeParameterUpperBounds(for: parameter).map(InlineMetadataDependencyNode.type)
        }
        return dependencies
    }

    private static func typeDependencies(_ type: TypeID, sema: SemaModule) -> [InlineMetadataDependencyNode] {
        switch sema.types.kind(of: type) {
        case let .classType(nominal):
            [.symbol(nominal.classSymbol)] + argumentDependencies(nominal.args)
        case let .typeParam(parameter):
            [.symbol(parameter.symbol)] + sema.symbols.typeParameterUpperBounds(for: parameter.symbol)
                .map(InlineMetadataDependencyNode.type)
        case let .functionType(function):
            (function.params + function.contextReceivers + function.throws + [function.returnType]
                + [function.receiver].compactMap { $0 }).map(InlineMetadataDependencyNode.type)
        case let .intersection(parts):
            parts.map(InlineMetadataDependencyNode.type)
        case let .kClassType(kClass):
            [.type(kClass.argument)]
        default:
            []
        }
    }

    private static func argumentDependencies(_ arguments: [TypeArg]) -> [InlineMetadataDependencyNode] {
        arguments.compactMap { argument in
            switch argument {
            case let .invariant(type), let .in(type), let .out(type): .type(type)
            case .star: nil
            }
        }
    }
}

final class LLVMBackendSession {
    private var bindings: LLVMCAPIBindings?
    private let keepContextAlive: Bool
    private var context: LLVMCAPIBindings.LLVMContextRef?

    init(keepContextAlive: Bool = false) {
        self.keepContextAlive = keepContextAlive
    }

    func loadBindings() -> LLVMCAPIBindings? {
        if let bindings { return bindings }
        let loaded = LLVMCAPIBindings.loadUsable()
        bindings = loaded
        return loaded
    }

    func reusableContext(for bindings: LLVMCAPIBindings) -> LLVMCAPIBindings.LLVMContextRef? {
        guard keepContextAlive else { return nil }
        if let context { return context }
        let created = bindings.createContext()
        context = created
        return created
    }

    deinit {
        if let context {
            bindings?.disposeContext(context)
        }
    }
}

extension LLVMCAPIBindings {
    func optimizeModule(
        _ module: LLVMModuleRef,
        targetMachine: LLVMTargetMachineRef,
        optLevel: OptimizationLevel
    ) -> String? {
        guard optLevel != .O0 else { return nil }
        guard let verifyModuleFn else {
            return "LLVM optimization requires LLVMVerifyModule."
        }
        var verificationMessage: UnsafeMutablePointer<CChar>?
        // ReturnStatusAction reports invalid input without aborting the compiler.
        let invalid = verifyModuleFn(module, 2, &verificationMessage)
        defer {
            if let verificationMessage { disposeMessageFn(verificationMessage) }
        }
        if invalid != 0 {
            let message = verificationMessage.map { String(cString: $0) } ?? "unknown verifier error"
            return "Invalid LLVM IR before optimization: \(message)"
        }
        return runPassPipeline(
            "default<O\(llvmOptLevel(optLevel))>",
            module: module,
            targetMachine: targetMachine
        )
    }

    func runPassPipeline(
        _ pipeline: String,
        module: LLVMModuleRef,
        targetMachine: LLVMTargetMachineRef
    ) -> String? {
        guard let runPassesFn,
              let createPassBuilderOptionsFn,
              let disposePassBuilderOptionsFn,
              let getErrorMessageFn,
              let disposeErrorMessageFn
        else {
            return "LLVM optimization requires the new pass manager C API (LLVMRunPasses)."
        }
        guard let options = createPassBuilderOptionsFn() else {
            return "LLVMCreatePassBuilderOptions returned null."
        }
        defer { disposePassBuilderOptionsFn(options) }

        let error = pipeline.withCString {
            runPassesFn(module, $0, targetMachine, options)
        }
        guard let error else { return nil }
        // LLVMGetErrorMessage consumes the error. Its string uses a different
        // disposer from LLVMDisposeMessage and must be released exactly once.
        guard let message = getErrorMessageFn(error) else {
            return "LLVM optimization pipeline '\(pipeline)' failed."
        }
        defer { disposeErrorMessageFn(message) }
        return "LLVM optimization pipeline '\(pipeline)' failed: \(String(cString: message))"
    }
}

extension NativeEmitter {
    // LLVM declarations are keyed by name. A zero-argument bootstrap call can precede a
    // wider call, while an indirect virtual call uses its own arity-qualified declaration.
    static func maxKIRArgumentCountByExternalCallee(
        body: [KIRInstruction],
        interner: StringInterner
    ) -> [String: Int] {
        let calls = body.lazy.compactMap { instruction -> (name: String, argumentCount: Int)? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return nil }
            return (interner.resolve(callee), arguments.count)
        }
        return requireLeanResult(LeanExternalCalleePlanner.maxArgumentCounts(for: calls))
    }

    static func effectiveExternalCalleeNameForArity(_ calleeName: String, argumentCount: Int) -> String {
        let kind = LeanExternalCalleePlanner.kind(for: calleeName)
        let selection = requireLeanResult(LeanExternalCalleePlanner.selectEntry(kind: kind, argumentCount: argumentCount))
        return selection == .canonicalStringLength ? LeanExternalCalleePlanner.canonicalStringLengthName : calleeName
    }

    static func isStringLengthAggregateAccessorName(_ calleeName: String) -> Bool {
        calleeName == "length"
            || calleeName == "__kk_string_struct_get_length"
            || calleeName == "kk_string_struct_get_length"
    }

    static func runtimePrimitiveAlias(
        for calleeName: String,
        resolvedSymbol: SymbolID?
    ) -> String? {
        let hasValidResolvedSymbol = if let resolvedSymbol, resolvedSymbol != .invalid {
            true
        } else {
            false
        }
        let kind = LeanExternalCalleePlanner.kind(for: calleeName)
        let alias = requireLeanResult(LeanExternalCalleePlanner.primitiveAlias(
            for: kind,
            hasValidResolvedSymbol: hasValidResolvedSymbol
        ))
        return alias == .none ? nil : alias.runtimeName
    }
}

public final class StdlibBuildTiming {
    private let path: String
    private let identifier: String
    private let kind: String
    private let startUptime: TimeInterval

    private init(path: String, kind: String) {
        self.path = path
        self.kind = kind
        identifier = UUID().uuidString
        startUptime = ProcessInfo.processInfo.systemUptime
    }

    public static func start(kind: String) -> StdlibBuildTiming? {
        start(kind: kind, path: ProcessInfo.processInfo.environment["KSWIFTK_STDLIB_TIMINGS"])
    }

    static func start(kind: String, path: String?) -> StdlibBuildTiming? {
        guard let path, !path.isEmpty else { return nil }
        let timing = StdlibBuildTiming(path: path, kind: kind)
        timing.append(event: "start", success: nil)
        return timing
    }

    public func finish(success: Bool) {
        append(event: "end", success: success)
    }

    private func append(event: String, success: Bool?) {
        var record: [String: Any] = [
            "version": 1,
            "id": identifier,
            "kind": kind,
            "event": event,
            "pid": Int(getpid()),
            "timestamp": Date().timeIntervalSince1970,
        ]
        if let success {
            record["success"] = success
            record["elapsed_seconds"] = max(0, ProcessInfo.processInfo.systemUptime - startUptime)
        }
        guard var data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else {
            return
        }
        data.append(0x0A)
        let fd = path.withCString { open($0, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600) }
        guard fd >= 0 else { return }
        defer { close(fd) }
        var status = stat()
        guard fstat(fd, &status) == 0, status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { return }
        guard flock(fd, LOCK_EX) == 0 else { return }
        defer { _ = flock(fd, LOCK_UN) }
        data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                let count = write(fd, base.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                offset += count
            }
        }
    }
}
