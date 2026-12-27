import Foundation

protocol CompilerPlugin: Sendable {
    var id: String { get }

    /// Declarative JVM classpath capability probes; existing plugins opt out by default.
    var jvmClasspathCapabilities: [JVMClasspathCapability] { get }

    /// Exclusions contributed by JVM framework plugins; default is no exclusions.
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] { get }

    /// Exact classpath superclass rewrites; default is no rewrite.
    var jvmClasspathSuperclassRewriteRules: [JVMClasspathSuperclassRewriteRule] { get }

    /// Synthetic JVM declarations from a stateless classpath hook; default is no-op.
    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext)

    /// Lower one already-bound JVM call. Nil leaves the next route eligible.
    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult?

    /// Sema-phase transform, run after declaration annotations have been
    /// canonicalized to FQ names and before validation passes consume
    /// symbol flags (modality, overrides, inheritance checks).
    func applySemaTransform(_ context: CompilerPluginSemaContext)

    /// Sema-phase transform, run after `bindInheritanceEdges` has populated
    /// `directSupertypes`/`supertypeTypeArgs` and the bundled-supertype
    /// patches have settled, but before override/sealed/delegation
    /// validation. Plugins that must inspect a declaration's resolved
    /// supertypes (e.g. no-arg's superclass constructor check) implement
    /// this hook instead of `applySemaTransform`.
    func applyPostInheritanceSemaTransform(_ context: CompilerPluginSemaContext)

    var loweringPasses: [any LoweringPass] { get }
}

extension CompilerPlugin {
    var jvmClasspathCapabilities: [JVMClasspathCapability] { [] }
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] { [] }
    var jvmClasspathSuperclassRewriteRules: [JVMClasspathSuperclassRewriteRule] { [] }
    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {}
    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? { nil }
    func applySemaTransform(_ context: CompilerPluginSemaContext) {}
    func applyPostInheritanceSemaTransform(_ context: CompilerPluginSemaContext) {}
    var loweringPasses: [any LoweringPass] { [] }
}

struct CompilerPluginSemaContext {
    let ast: ASTModule
    let symbols: SymbolTable
    let types: TypeSystem
    let bindings: BindingTable
    let diagnostics: DiagnosticEngine
    let interner: StringInterner
    let pluginConfig: CompilerPluginConfig
    let sema: SemaModule
}

struct CompilerPluginConfig {
    private(set) var values: [String: [String: [String]]] = [:]

    static func parse(frontendFlags: [String]) -> CompilerPluginConfig {
        parseWithLean(frontendFlags: frontendFlags)
    }

    private static func parseWithLean(frontendFlags: [String]) -> CompilerPluginConfig {
        let input = LeanCLIArguments.encode(frontendFlags)
        let output = requireLeanResult(LeanParser.pluginOptionsPlan(input))
        guard let entries = decodePluginOptionsOutput(output) else {
            preconditionFailure("Lean plugin-options output could not be decoded")
        }
        var config = CompilerPluginConfig()
        for entry in entries {
            config.values[entry.pluginID, default: [:]][entry.key, default: []].append(entry.value)
        }
        return config
    }

    private static func decodePluginOptionsOutput(
        _ bytes: [UInt8]
    ) -> [(pluginID: String, key: String, value: String)]? {
        var position = 0
        guard let count = readU64(bytes, position: &position) else { return nil }
        var entries: [(pluginID: String, key: String, value: String)] = []
        entries.reserveCapacity(count)
        for _ in 0 ..< count {
            guard let pluginID = readFrame(bytes, position: &position),
                  let key = readFrame(bytes, position: &position),
                  let value = readFrame(bytes, position: &position)
            else { return nil }
            entries.append((
                pluginID: String(decoding: pluginID, as: UTF8.self),
                key: String(decoding: key, as: UTF8.self),
                value: String(decoding: value, as: UTF8.self)
            ))
        }
        guard position == bytes.count else { return nil }
        return entries
    }

    private static func readU64(_ bytes: [UInt8], position: inout Int) -> Int? {
        guard position >= 0, position + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for index in 0 ..< 8 {
            value |= UInt64(bytes[position + index]) << UInt64(index * 8)
        }
        guard value <= UInt64(Int.max) else { return nil }
        position += 8
        return Int(value)
    }

    private static func readFrame(_ bytes: [UInt8], position: inout Int) -> [UInt8]? {
        guard let length = readU64(bytes, position: &position),
              length <= bytes.count - position
        else { return nil }
        let frame = Array(bytes[position ..< position + length])
        position += length
        return frame
    }

    func optionValues(for pluginID: String, key: String) -> [String] {
        values[pluginID]?[key] ?? []
    }
}

enum CompilerPluginRegistry {
    static let builtins: [any CompilerPlugin] = [
        AllOpenPlugin(),
        NoArgPlugin(),
        ParcelizePlugin(),
        KotlinxSerializationPlugin(),
        SamWithReceiverPlugin(),
        AssignmentPlugin(),
        PowerAssertPlugin(),
        LombokPlugin(),
        ComposePlugin(),
    ]

    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var dynamicPluginsCache: [String: [any CompilerPlugin]] = [:]

    static func plugins(for options: CompilerOptions) -> [any CompilerPlugin] {
        let pluginFlags = options.frontendFlags.filter { $0.hasPrefix("-Xplugin=") || $0.hasPrefix("plugin:") }
        guard !pluginFlags.isEmpty else {
            return builtins
        }
        let cacheKey = pluginFlags.joined(separator: "\n")
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = dynamicPluginsCache[cacheKey] {
            return cached
        }

        var result = builtins
        for flag in options.frontendFlags where flag.hasPrefix("-Xplugin=") {
            let jarPath = String(flag.dropFirst("-Xplugin=".count))
            if let descriptor = try? JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: jarPath) {
                result.append(JvmCompilerPlugin(jarPath: jarPath, descriptor: descriptor))
            }
        }
        dynamicPluginsCache[cacheKey] = result
        return result
    }

    static func clearDynamicPluginsCache() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        dynamicPluginsCache.removeAll()
    }

    static func semaContext(
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        options: CompilerOptions,
        sema: SemaModule
    ) -> CompilerPluginSemaContext {
        CompilerPluginSemaContext(
            ast: ast,
            symbols: symbols,
            types: types,
            bindings: bindings,
            diagnostics: diagnostics,
            interner: interner,
            pluginConfig: CompilerPluginConfig.parse(frontendFlags: options.frontendFlags),
            sema: sema
        )
    }
}

extension DataFlowSemaPhase {
    /// Runs every built-in plugin's Sema transform. Invoked after
    /// `canonicalizeDeclarationAnnotations` so trigger annotations are
    /// already resolved to canonical FQ names, and before inheritance /
    /// override validation so flag changes take effect.
    func runCompilerPluginTransforms(
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        bindings: BindingTable,
        sema: SemaModule,
        ctx: CompilationContext
    ) {
        let pluginCtx = CompilerPluginRegistry.semaContext(
            ast: ast,
            symbols: symbols,
            types: types,
            bindings: bindings,
            diagnostics: ctx.diagnostics,
            interner: ctx.interner,
            options: ctx.options,
            sema: sema
        )
        for plugin in CompilerPluginRegistry.plugins(for: ctx.options) {
            plugin.applySemaTransform(pluginCtx)
        }
    }

    /// Runs every active plugin's post-inheritance Sema transform.
    /// Invoked after `bindInheritanceEdges` and the bundled-supertype
    /// patches so `directSupertypes`/`supertypeTypeArgs` are populated,
    /// and before override/sealed/delegation validation.
    func runCompilerPluginPostInheritanceTransforms(
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        bindings: BindingTable,
        sema: SemaModule,
        ctx: CompilationContext
    ) {
        let pluginCtx = CompilerPluginRegistry.semaContext(
            ast: ast,
            symbols: symbols,
            types: types,
            bindings: bindings,
            diagnostics: ctx.diagnostics,
            interner: ctx.interner,
            options: ctx.options,
            sema: sema
        )
        for plugin in CompilerPluginRegistry.plugins(for: ctx.options) {
            plugin.applyPostInheritanceSemaTransform(pluginCtx)
        }
    }
}
