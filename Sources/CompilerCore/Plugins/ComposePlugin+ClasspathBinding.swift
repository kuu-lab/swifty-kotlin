import struct CompilerJVMABI.JVMImportedComposeCall
/// Per-index state for plugin-owned projected calls. Only explicit FileID
/// registration by a producer can authorize a projected method.
final class JVMClasspathPluginBindings {
    private var projectedCalls: [FileID: (method: JVMForeignMethod, composable: JVMImportedComposeCall?)] = [:]
    private var supplementalMethods: [FileID: (projection: JVMClasspathSupplementalMethodProjection, range: SourceRange)] = [:]
    private(set) var importedCalls: [SymbolID: JVMImportedComposeCall] = [:]
    private(set) var composableSymbols: Set<SymbolID> = []
    private(set) var contentSymbols: Set<SymbolID> = []
    private(set) var callbackParameters: [SymbolID: Set<Int>] = [:]

    func registerProjectedCall(_ method: JVMForeignMethod, composable: JVMImportedComposeCall?, for file: FileID) {
        projectedCalls[file] = (method, composable)
    }

    func removeProjectedCall(for file: FileID) {
        projectedCalls.removeValue(forKey: file)
    }

    var projectedMethodKeys: Set<String> {
        Set(projectedCalls.values.map { $0.method.owner + "." + $0.method.name + $0.method.descriptor })
    }

    func containsProjectedSource(_ file: FileID) -> Bool { projectedCalls[file] != nil }

    func projectedCall(file: FileID, symbol: SymbolID) -> (method: JVMForeignMethod, hasExtensionReceiver: Bool)? {
        guard let contract = projectedCalls[file] else { return nil }
        importedCalls[symbol] = contract.composable
        return (contract.method, contract.composable?.hasExtensionReceiver == true)
    }

    /// Only the emitted supplemental declaration may authorize its binding.
    /// Other members in the same classfile stub, including overloads, are
    /// resolved by the ordinary member binder.
    func registerSupplementalMethod(_ projection: JVMClasspathSupplementalMethodProjection,
                                    for file: FileID, offsets: Range<Int>) {
        let range = SourceRange(
            start: SourceLocation(file: file, offset: offsets.lowerBound),
            end: SourceLocation(file: file, offset: offsets.upperBound)
        )
        supplementalMethods[file] = (projection, range)
    }

    func bindSupplementalMethod(at site: SourceRange, name: String, symbol: SymbolID, in classpath: JVMClasspathIndex) -> Bool {
        guard let binding = supplementalMethods[site.start.file],
              site.start.offset < site.end.offset, binding.range.contains(site) else { return false }
        return binding.projection.bind(name: name, symbol: symbol, in: classpath)
    }

    func record(_ facts: JVMClasspathPluginBindingFacts, for symbol: SymbolID) {
        if facts.isComposable { composableSymbols.insert(symbol) }
        else if let callbacks = facts.callbackParameters { callbackParameters[symbol] = callbacks }
    }

    func recordContentBinding(for symbol: SymbolID) {
        contentSymbols.insert(symbol)
    }

    // Preserve the original partial reset of eager marker state only.
    func resetEagerSymbols() { composableSymbols = [] }
}

struct JVMClasspathPluginBindingFacts {
    var isComposable = false
    var callbackParameters: Set<Int>? = nil
}

struct JVMClasspathPluginMemberSelection {
    let method: JVMForeignMethod
    let facts: JVMClasspathPluginBindingFacts
    let requiresDefaults: Bool
}

struct JVMClasspathPluginCandidateMatch {
    let eligible: Bool
    let callbackParameters: Set<Int>?
}

/// Compose-owned typed candidate decisions shared by the early selection and
/// ordinary resolver. The generic binder still owns symbol/descriptor matching
/// and records the selected method/default argument bridge.
struct JVMClasspathPluginCandidateBinding {
    let classpath: JVMClasspathIndex
    let name: String
    let names: [String?]
    let signature: FunctionSignature
    let descriptorTypes: [JVMValueType]
    let sema: SemaModule
    let ctx: CompilationContext
    let stubCallbacks: Set<Int>

    func selectMember(from candidates: [JVMForeignMethod]) -> JVMClasspathPluginMemberSelection? {
        let composeMethods = candidates.filter {
            !$0.isStatic && $0.sourceName == name && $0.kotlinComposeABI != nil
                && $0.kotlinFunction?.parameters.map(\.name) == names
                && classpath.matchesComposeMemberStub(
                    $0, sourceName: name, sourceTypes: signature.parameterTypes,
                    composableParameters: stubCallbacks, sema: sema, ctx: ctx
                )
                && zip($0.parameters, descriptorTypes).allSatisfy { $0.descriptor == $1.descriptor
                    || $0.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true
                        && $1.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true }
        }
        if composeMethods.count == 1, let method = composeMethods.first {
            return JVMClasspathPluginMemberSelection(method: method,
                facts: ComposePlugin.facadeBindingFacts(method, in: classpath), requiresDefaults: false)
        }
        let callbackMembers = stubCallbacks.isEmpty ? [] : candidates.filter {
            let function = classpath.kotlinFunction($0)
            let matchesLoweredCallbacks = function?.receiver != nil
                || composeCallbackParameters($0) == stubCallbacks
            return $0.sourceName == name && $0.kotlinFunction?.composableParameters == stubCallbacks
                && matchesLoweredCallbacks
                && $0.matchesComposeCallbackMember(parameters: descriptorTypes, names: names)
                && classpath.matchesComposableCallbackTypes(
                    $0, sourceTypes: signature.parameterTypes, callbackParameters: stubCallbacks, sema: sema, ctx: ctx
                )
        }
        if callbackMembers.count == 1, let method = callbackMembers.first {
            return JVMClasspathPluginMemberSelection(method: method,
                facts: .init(callbackParameters: method.kotlinFunction?.composableParameters ?? []), requiresDefaults: true)
        }
        return nil
    }

    func matchOrdinaryCandidate(_ method: JVMForeignMethod) -> JVMClasspathPluginCandidateMatch {
        let callbacks = composeCallbackParameters(method)
        let declaredCallbacks = callbacks ?? method.kotlinFunction?.composableParameters ?? []
        let callbackTypesMatch = stubCallbacks.isEmpty || classpath.matchesComposableCallbackTypes(
            method, sourceTypes: signature.parameterTypes, callbackParameters: stubCallbacks, sema: sema, ctx: ctx
        )
        return JVMClasspathPluginCandidateMatch(eligible: declaredCallbacks == stubCallbacks && callbackTypesMatch,
            callbackParameters: callbacks)
    }

    func matchesAlternateABI(_ method: JVMForeignMethod, callbackParameters: Set<Int>?) -> Bool {
        isComposeMemberCall(method)
            || callbackParameters == stubCallbacks && !stubCallbacks.isEmpty
            || method.matchesComposeCallbackMember(parameters: descriptorTypes, names: names)
    }

    func ordinaryFacts(for method: JVMForeignMethod) -> JVMClasspathPluginBindingFacts {
        if isComposeMemberCall(method) { return .init(isComposable: true) }
        return .init(callbackParameters: composeCallbackParameters(method))
    }

    private func composeCallbackParameters(_ method: JVMForeignMethod) -> Set<Int>? {
        guard !method.isStatic, method.parameters.count == descriptorTypes.count,
              let function = classpath.kotlinFunction(method), !function.isSuspend, function.receiver == nil,
              function.parameters.count == method.parameters.count else { return nil }
        let callbacks = Set(function.parameters.indices.filter { index in
            if case .function(_, _, _, _, false, _, true) = function.parameters[index].type { return true }
            return false
        })
        return LeanJVMComposeABI.matchesCallbackCarriers(
            physical: method.parameters, logical: descriptorTypes, callbacks: callbacks, leadingParameterCount: 0
        ) ? callbacks : nil
    }

    private func isComposeMemberCall(_ method: JVMForeignMethod) -> Bool {
        guard let function = classpath.kotlinFunction(method) else { return false }
        let parameterCount = classpath.kotlinFunctionParameterCount(function)
        guard classpath.isComposeMemberABI(method, function: function, parameterCount: parameterCount) else { return false }
        let sourceCount = function.parameters.count + (function.receiver == nil ? 0 : 1)
        guard sourceCount == descriptorTypes.count, method.parameters.count >= descriptorTypes.count else { return false }
        return zip(method.parameters.prefix(descriptorTypes.count), descriptorTypes).allSatisfy { physical, logical in
            let expected: JVMValueType = logical == .unit ? .reference("kotlin/Unit", nullable: false) : logical
            return physical.descriptor == expected.descriptor || classpath.importedValueCarrier(for: expected)?.descriptor == physical.descriptor
        }
    }
}

extension ComposePlugin {
    static func facadeBindingFacts(_ method: JVMForeignMethod, in classpath: JVMClasspathIndex) -> JVMClasspathPluginBindingFacts {
        guard classpath.hasComposableLambdaFactory, let function = method.kotlinFunction else { return .init() }
        return .init(callbackParameters: function.composableParameters)
    }

    static func candidateBinding(classpath: JVMClasspathIndex, site: SourceRange, name: String, names: [String?],
                                 signature: FunctionSignature, descriptorTypes: [JVMValueType], sema: SemaModule,
                                 ctx: CompilationContext) -> JVMClasspathPluginCandidateBinding {
        JVMClasspathPluginCandidateBinding(classpath: classpath, name: name, names: names, signature: signature,
            descriptorTypes: descriptorTypes, sema: sema, ctx: ctx,
            stubCallbacks: classpath.hasComposableLambdaFactory ? composableStubParameters(at: site, in: ctx) : [])
    }
    private static func composableStubParameters(at site: SourceRange, in ctx: CompilationContext) -> Set<Int> {
        guard let ast = ctx.ast, let file = ast.file(for: site.start.file) else { return [] }
        func function(in declarations: [DeclID]) -> FunDecl? {
            for declaration in declarations {
                switch ast.arena.decl(declaration) {
                case let .funDecl(function) where function.range == site:
                    return function
                case let .classDecl(owner):
                    let children = owner.memberFunctions + owner.nestedClasses + owner.nestedObjects
                    if let found = function(in: children + [owner.companionObject].compactMap { $0 }) { return found }
                case let .interfaceDecl(owner):
                    let children = owner.memberFunctions + owner.nestedClasses + owner.nestedObjects
                    if let found = function(in: children + [owner.companionObject].compactMap { $0 }) { return found }
                case let .objectDecl(owner):
                    if let found = function(in: owner.memberFunctions + owner.nestedClasses + owner.nestedObjects) { return found }
                default:
                    continue
                }
            }
            return nil
        }
        guard let stub = function(in: file.topLevelDecls) else { return [] }
        return Set(stub.valueParams.indices.filter { index in
            stub.valueParams[index].type.map { type in
                typeRefHasAnnotation(type, arena: ast.arena) {
                    isComposableAnnotation($0.name, allowShort: true)
                }
            } ?? false
        })
    }
}
