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
    private static let loweringPlugins: [any CompilerPlugin] = [metro] + frameworkPlugins

    static let ordered: [JVMClasspathExposureRule] = plugins.flatMap { $0.jvmClasspathExposureRules }

    static let superclassRewrites: [JVMClasspathSuperclassRewriteRule] =
        plugins.flatMap { $0.jvmClasspathSuperclassRewriteRules }

    static func excludesClasspathClass(_ info: JVMClassInfo) -> Bool {
        plugins.contains { $0.excludesJVMClasspathClass(info) }
    }

    static func excludesPlannerOwnedMethod(_ method: JVMForeignMethod, hasKotlinMetadata: Bool) -> Bool {
        plugins.contains { $0.excludesJVMClasspathMethod(method, hasKotlinMetadata: hasKotlinMetadata) }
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

    static func lowerCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? {
        try firstLoweredCall { try $0.lowerJVMCall(context) }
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
