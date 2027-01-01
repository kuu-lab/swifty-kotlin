import CompilerCore
import Foundation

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

extension KIRModule {
    /// Inline artifacts select the earliest saved body, including an explicitly empty one.
    func inlineArtifactBody(for function: KIRFunction) -> [KIRInstruction] {
        inlineBodiesBeforeFinallyLowering[function.symbol]
            ?? inlineBodiesBeforeCoroutineLowering[function.symbol]
            ?? function.body
    }

    /// Snapshot the current declarations in arena order; duplicate symbols retain the last entry.
    func inlineArtifactFunctionsBySymbol() -> [SymbolID: KIRFunction] {
        var functions: [SymbolID: KIRFunction] = [:]
        for declaration in arena.declarations {
            if case let .function(function) = declaration {
                functions[function.symbol] = function
            }
        }
        return functions
    }
}

enum InlineMetadataDependencies {
    static func collect(
        module: KIRModule,
        sema: SemaModule,
        additionalBodySymbols: Set<SymbolID> = []
    ) -> Set<SymbolID> {
        var roots: [SymbolID] = []
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration,
                  function.isInline || additionalBodySymbols.contains(function.symbol)
            else { continue }
            let body = module.inlineArtifactBody(for: function)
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

    private let bindingLoader: () -> LLVMCAPIBindings?

    init(
        keepContextAlive: Bool = false,
        bindingLoader: @escaping () -> LLVMCAPIBindings? = { LLVMCAPIBindings.loadUsable() }
    ) {
        self.keepContextAlive = keepContextAlive
        self.bindingLoader = bindingLoader
    }

    func loadBindings() -> LLVMCAPIBindings? {
        if let bindings { return bindings }
        let loaded = bindingLoader()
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
        struct CallShape: Hashable {
            let callee: InternedString
            let argumentCount: Int
        }
        // Repeating an identical raw callee and argument count cannot change
        // the Lean planner's maximum. Preserve the first occurrence and
        // every distinct arity; aliases are still resolved by the planner.
        var seen: Set<CallShape> = []
        var calls: [(name: String, argumentCount: Int)] = []
        for instruction in body {
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  seen.insert(CallShape(callee: callee, argumentCount: arguments.count)).inserted
            else { continue }
            calls.append((interner.resolve(callee), arguments.count))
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
