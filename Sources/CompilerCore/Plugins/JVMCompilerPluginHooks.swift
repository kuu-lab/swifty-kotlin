import Foundation

/// Classfile-level facts a JVM plugin can require before its framework hooks
/// are enabled. A future classpath adapter supplies the lookup implementation;
/// no registry, classpath or backend model is exposed to the declaration.
enum JVMClasspathCapabilityProbe: Equatable, Sendable {
    case classFile(name: String, requiresKotlinMetadata: Bool)
    case method(owner: String, name: String, descriptor: String, isStatic: Bool?)
}

/// Each capability requires every declared probe, in source order. An empty
/// probe list does not activate a capability accidentally.
struct JVMClasspathCapability: Equatable, Sendable {
    let id: String
    let requiredProbes: [JVMClasspathCapabilityProbe]

    func isAvailable(using matches: (JVMClasspathCapabilityProbe) -> Bool) -> Bool {
        !requiredProbes.isEmpty && requiredProbes.allSatisfy(matches)
    }
}

/// A stateless, ordered classpath exclusion. A method probe must match the
/// original descriptor and any explicit owner/static/metadata requirements.
struct JVMClasspathExposureRule: Equatable, Sendable {
    let methodProbe: JVMClasspathCapabilityProbe
    let requiresKotlinMetadata: Bool
}

/// One exact child/parent/signature rewrite. Binary names are retained until
/// the classpath renderer formats the existing Kotlin constructor reference.
struct JVMClasspathSuperclassRewriteRule: Equatable, Sendable {
    let parent: String
    let child: String
    let requiredSignatureFragment: String
    let typeArguments: [String]
}

/// A verified classfile property getter and optional supplemental Kotlin source.
struct JVMClasspathSupplementalPropertyProjection {
    let sourceName: String
    let source: String?
    let getter: JVMForeignMethod
}

/// An exact parent type's Kotlin metadata argument substitutions.
struct JVMClasspathSupertypeArgumentRewriteRule: Equatable, Sendable {
    let parent: String
    let replacements: [String: String]
}

/// A plugin-owned synthetic source slot. The state value is always a FileID,
/// local to one JVMClasspathIndex and never shared across compilations.
struct JVMPluginFileStateKey: Hashable, Sendable {
    let pluginID: String
    let declaration: String
}

/// The existing classpath view and source manager, not the full CompilationContext
/// or dynamic registry. Register exactly the emitted source's file identity.
struct JVMPluginSyntheticDeclarationContext {
    let classpath: JVMClasspathIndex
    let sourceManager: SourceManager

    func register(_ source: String, path: String, key: JVMPluginFileStateKey) {
        let file = sourceManager.addGeneratedJVMDeclaration(
            path: path, contents: Data(source.utf8), provenance: .pluginGenerated
        )
        classpath.setPluginFile(file, for: key)
    }
}

/// A replacement classfile nominal source contract. An opaque interface is
/// retained even without an explicit lazy reference and terminates the source
/// dependency closure; other projected declarations retain normal traversal.
enum JVMClasspathNominalProjection {
    case opaqueInterface([JVMForeignMethod])
    case source(String)

    var isOpaqueInterface: Bool {
        if case .opaqueInterface = self { return true }
        return false
    }

    func render(name: String, functionDeclaration: (JVMForeignMethod) -> String) -> String {
        switch self {
        case let .opaqueInterface(methods):
            return "interface `\(name)` {\n" + methods.map { functionDeclaration($0) + "\n" }.joined() + "}\n"
        case let .source(source): return source
        }
    }
}

/// The actual source rendering role for plugin-owned declaration facts.
enum JVMClasspathSourceRole: Equatable {
    case fileFacade, nominalMember
}

/// Function-source facts contributed by a plugin.
struct JVMClasspathFunctionSourceProjection {
    let annotationPrefix: String
    let hasDefaultArguments: Bool
}

/// A supplemental source member and the exact classfile method it replaces.
struct JVMClasspathSupplementalMethodProjection {
    let sourceName: String
    let source: String
    let method: JVMForeignMethod
    let recordBinding: (JVMClasspathIndex, SymbolID) -> Void

    func replaces(_ candidate: JVMForeignMethod) -> Bool {
        candidate.name == method.name && candidate.descriptor == method.descriptor
    }

    func bind(name: String, symbol: SymbolID, in classpath: JVMClasspathIndex) -> Bool {
        guard name == sourceName else { return false }
        classpath.methods[symbol] = method
        recordBinding(classpath, symbol)
        return true
    }
}

/// A framework ABI may bind a method's result to one of its declaring
/// class's bounded type variables. Ordinary classfile erasure handling is
/// unchanged; these rules opt in only to an exact owner/signature shape.
struct JVMClasspathOwnerResultRule: Equatable, Sendable {
    let owner: String
    let resultTypeParameters: [String]

    func resultParameter(owner actualOwner: String, signature: String?) -> String? {
        guard actualOwner == owner, let signature else { return nil }
        return resultTypeParameters.first { signature.hasSuffix(")T\($0);") }
    }
}

/// Imported library property reification, after inherited members are loaded.
struct JVMClasspathImportedPropertyProjectionRule: Sendable {
    let key: JVMPluginFileStateKey
    let path: String
    let source: String
    let matches: @Sendable (JVMKotlinTopLevelProperty, JVMForeignMethod) -> Bool

    func select(in classpath: JVMClasspathIndex) -> JVMForeignMethod? {
        classpath.classes.values.sorted { $0.name < $1.name }.lazy
            .flatMap(\.kotlinTopLevelProperties).first { matches($0.source, $0.getter) }?.getter
    }

    func register(in classpath: JVMClasspathIndex, sourceManager: SourceManager) throws -> (file: FileID, getter: JVMForeignMethod)? {
        guard let getter = select(in: classpath) else { return nil }
        guard let file = sourceManager.addGeneratedJVMDeclaration(
            path: path, contents: Data(source.utf8), provenance: .importedProjection
        ) else { throw JVMClassfileFormatError() }
        classpath.setPluginFile(file, for: key)
        return (file, getter)
    }
}

/// An already-bound source call and the active builder that owns its emission.
/// This is synchronous and does not expose the dynamic plugin registry.
struct JVMPluginCallLoweringContext {
    let builder: JVMFunctionBuilder
    let binding: CallBinding
    let arguments: [CallArgument]
    let expression: ExprID
    let receiver: ExprID?
    let receiverValue: JVMValue?
    let expectedResult: JVMValueType?
}

/// Only the migrated framework classpath and lowering hooks are dispatched here. Keep this
/// independent of the dynamic plugin registry until classpath hook lifecycle
/// integration can preserve its existing authorization and per-context state.
enum JVMFrameworkClasspathExposureRules {
    private static let compose: any CompilerPlugin = ComposePlugin()
    private static let metro: any CompilerPlugin = MetroPlugin()
    private static let frameworkPlugins: [any CompilerPlugin] = [
        GlancePlugin(), WorkManagerPlugin(),
        AndroidXContextServicePlugin(), AndroidXLifecyclePlugin(), HiltPlugin(),
    ]
    // Compose projects initial UI contracts before the other frameworks.
    // Metro is injected last but has the first bound-call opportunity.
    private static let plugins: [any CompilerPlugin] = [compose] + frameworkPlugins + [metro]
    static let runtimeProbes = plugins.compactMap(\.jvmClasspathRuntimeProbe)
    private static let loweringPlugins: [any CompilerPlugin] = [metro] + frameworkPlugins
    // Only Compose contributes the classfile source projection today. Avoid
    // running default no-op hooks for every class in a large Android archive.
    private static let sourceProjectionPlugins: [any CompilerPlugin] = [compose]

    static let importedPropertyProjections = [CoroutineClasspathLibrary.contextIsActive]

    static func replacesImportedProperty(_ property: JVMKotlinTopLevelProperty, getter: JVMForeignMethod) -> Bool {
        importedPropertyProjections.contains { $0.matches(property, getter) }
    }

    static let ordered: [JVMClasspathExposureRule] = plugins.flatMap { $0.jvmClasspathExposureRules }

    static let ownerResultRules: [JVMClasspathOwnerResultRule] = plugins.flatMap { $0.jvmClasspathOwnerResultRules }

    static func allowsNominalCompanion(_ info: JVMClassInfo) -> Bool {
        CoroutineClasspathNominalPolicy.allowsCompanion(info)
    }

    static func ownerResultParameter(owner: String, signature: String?) -> String? {
        for rule in ownerResultRules {
            if let parameter = rule.resultParameter(owner: owner, signature: signature) { return parameter }
        }
        return nil
    }

    static let superclassRewrites: [JVMClasspathSuperclassRewriteRule] =
        plugins.flatMap { $0.jvmClasspathSuperclassRewriteRules }

    static func excludesClasspathClass(_ info: JVMClassInfo) -> Bool {
        plugins.contains { $0.excludesJVMClasspathClass(info) }
    }

    static func excludesPlannerOwnedMethod(_ method: JVMForeignMethod, hasKotlinMetadata: Bool) -> Bool {
        plugins.contains { $0.excludesJVMClasspathMethod(method, hasKotlinMetadata: hasKotlinMetadata) }
    }

    static let supertypeArgumentRewrites: [JVMClasspathSupertypeArgumentRewriteRule] =
        plugins.flatMap { $0.jvmClasspathSupertypeArgumentRewriteRules }

    static func rewriteSupertypeArguments(parent: String, arguments: [String]) -> [String]? {
        guard let rule = supertypeArgumentRewrites.first(where: { $0.parent == parent }) else { return nil }
        return arguments.map { rule.replacements[$0] ?? $0 }
    }

    static func injectSyntheticDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        for plugin in plugins {
            plugin.injectSyntheticJVMDeclarations(context)
        }
    }

    static func finalizeSyntheticDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        for plugin in plugins {
            plugin.finalizeSyntheticJVMDeclarations(context)
        }
    }

    static func functionSourceProjection(_ method: JVMForeignMethod, role: JVMClasspathSourceRole) -> JVMClasspathFunctionSourceProjection? {
        for plugin in sourceProjectionPlugins {
            if let projection = plugin.jvmClasspathFunctionSourceProjection(method, role: role) { return projection }
        }
        return nil
    }

    static func propertySourceAnnotation(_ getter: JVMForeignMethod, role: JVMClasspathSourceRole) -> String? {
        for plugin in sourceProjectionPlugins {
            if let annotation = plugin.jvmClasspathPropertySourceAnnotation(getter, role: role) { return annotation }
        }
        return nil
    }

    static func nominalProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathNominalProjection? {
        for plugin in sourceProjectionPlugins {
            if let projection = plugin.jvmClasspathNominalProjection(info, in: classpath) { return projection }
        }
        return nil
    }

    static func supplementalMethodProjection(_ info: JVMClassInfo, named name: String? = nil, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalMethodProjection? {
        for plugin in sourceProjectionPlugins {
            if let projection = plugin.jvmClasspathSupplementalMethodProjection(info, named: name, in: classpath) { return projection }
        }
        return nil
    }

    static func exposesTopLevelProperty(_ property: JVMKotlinTopLevelProperty, getter: JVMForeignMethod,
                                        owner: JVMClassInfo, in classpath: JVMClasspathIndex) -> Bool {
        sourceProjectionPlugins.allSatisfy { $0.exposesJVMClasspathTopLevelProperty(property, getter: getter, owner: owner, in: classpath) }
    }

    static func supplementalPropertyProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalPropertyProjection? {
        for plugin in sourceProjectionPlugins {
            if let projection = plugin.jvmClasspathSupplementalPropertyProjection(info, in: classpath) { return projection }
        }
        return nil
    }

    static func lowerCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? {
        try firstLoweredCall { try $0.lowerJVMCall(context) }
    }

    static func facadeBindingFacts(_ method: JVMForeignMethod, in classpath: JVMClasspathIndex) -> JVMClasspathPluginBindingFacts {
        ComposePlugin.facadeBindingFacts(method, in: classpath)
    }

    static func candidateBinding(classpath: JVMClasspathIndex, site: SourceRange, name: String, names: [String?],
                                 signature: FunctionSignature, descriptorTypes: [JVMValueType], sema: SemaModule,
                                 ctx: CompilationContext) -> JVMClasspathPluginCandidateBinding {
        ComposePlugin.candidateBinding(classpath: classpath, site: site, name: name, names: names,
            signature: signature, descriptorTypes: descriptorTypes, sema: sema, ctx: ctx)
    }

    /// Preserve the same ordered first-handled result, including a handled
    /// call whose value is nil. An error stops dispatch immediately.
    static func firstLoweredCall(
        _ attempt: (any CompilerPlugin) throws -> JVMIntrinsicResult?
    ) rethrows -> JVMIntrinsicResult? {
        for plugin in loweringPlugins {
            if let result = try attempt(plugin) { return result }
        }
        return nil
    }
}
