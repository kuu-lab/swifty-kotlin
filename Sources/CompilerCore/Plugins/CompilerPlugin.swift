import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

protocol CompilerPlugin: Sendable {
    var id: String { get }

    /// Optional runtime linkage probe; registered built-ins determine lazy classpath prefixes.
    var jvmClasspathRuntimeProbe: JVMClasspathRuntimeProbe? { get }

    /// Declarative JVM classpath capability probes; existing plugins opt out by default.
    var jvmClasspathCapabilities: [JVMClasspathCapability] { get }

    /// Exclusions contributed by JVM framework plugins; default is no exclusions.
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] { get }

    /// Stateless classifier for framework ABI shapes owned by verified planners.
    /// This keeps their descriptor decisions single-sourced rather than duplicating
    /// the planner's implementation in a declarative method-probe table.
    func excludesJVMClasspathMethod(_ method: JVMForeignMethod, hasKotlinMetadata: Bool) -> Bool

    /// Exact classifier exclusion before the exposed classpath view is built.
    func excludesJVMClasspathClass(_ info: JVMClassInfo) -> Bool

    /// Exact classpath superclass rewrites; default is no rewrite.
    var jvmClasspathSuperclassRewriteRules: [JVMClasspathSuperclassRewriteRule] { get }

    /// Exact Kotlin-metadata argument substitutions for a superclass owner.
    var jvmClasspathSupertypeArgumentRewriteRules: [JVMClasspathSupertypeArgumentRewriteRule] { get }

    /// Synthetic JVM declarations from a stateless classpath hook; default is no-op.
    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext)

    /// Lower one already-bound JVM call. Nil leaves the next route eligible.
    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult?

    /// Project remaining synthetic JVM declarations after all classpath stubs.
    /// Existing plugins do nothing unless they require this later phase.
    func finalizeSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext)

    /// Framework-specific bounded owner result variables; ordinary classfile generic rules are unchanged.
    var jvmClasspathOwnerResultRules: [JVMClasspathOwnerResultRule] { get }

    /// A plugin may replace a nominal source contract or constrain its property exposures.
    /// Default implementations leave ordinary classfile rendering unchanged.
    func jvmClasspathNominalProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathNominalProjection?
    func jvmClasspathSupplementalMethodProjection(_ info: JVMClassInfo, named name: String?, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalMethodProjection?
    func exposesJVMClasspathTopLevelProperty(_ property: JVMKotlinTopLevelProperty, getter: JVMForeignMethod,
                                            owner: JVMClassInfo, in classpath: JVMClasspathIndex) -> Bool

    func jvmClasspathSupplementalPropertyProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalPropertyProjection?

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

    func jvmGeneratedDeclarations(in program: JVMProgramBuilder) -> (any JVMGeneratedDeclarationContribution)?

    var loweringPasses: [any LoweringPass] { get }
}

extension CompilerPlugin {
    var jvmClasspathRuntimeProbe: JVMClasspathRuntimeProbe? { nil }
    var jvmClasspathCapabilities: [JVMClasspathCapability] { [] }
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] { [] }
    func excludesJVMClasspathMethod(_ method: JVMForeignMethod, hasKotlinMetadata: Bool) -> Bool { false }
    func excludesJVMClasspathClass(_ info: JVMClassInfo) -> Bool { false }
    var jvmClasspathSuperclassRewriteRules: [JVMClasspathSuperclassRewriteRule] { [] }
    var jvmClasspathSupertypeArgumentRewriteRules: [JVMClasspathSupertypeArgumentRewriteRule] { [] }
    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {}
    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? { nil }
    func finalizeSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {}
    var jvmClasspathOwnerResultRules: [JVMClasspathOwnerResultRule] { [] }
    func jvmClasspathNominalProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathNominalProjection? { nil }
    func jvmClasspathSupplementalMethodProjection(_ info: JVMClassInfo, named name: String?, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalMethodProjection? { nil }
    func exposesJVMClasspathTopLevelProperty(_ property: JVMKotlinTopLevelProperty, getter: JVMForeignMethod,
                                            owner: JVMClassInfo, in classpath: JVMClasspathIndex) -> Bool { true }
    func jvmClasspathSupplementalPropertyProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalPropertyProjection? { nil }
    func applySemaTransform(_ context: CompilerPluginSemaContext) {}
    func applyPostInheritanceSemaTransform(_ context: CompilerPluginSemaContext) {}
    func jvmGeneratedDeclarations(in program: JVMProgramBuilder) -> (any JVMGeneratedDeclarationContribution)? { nil }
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
    var lombokConfigSnapshot: LombokConfigSnapshot? = nil
    let sema: SemaModule

    /// Preserve the own-then-enclosing type interning order and the
    /// enclosing-then-own signature parameter order used by both plugins.
    func nominalSelfType(for symbol: SymbolID) -> (nominal: ClassType, ownParameters: [SymbolID], parameters: [SymbolID]) {
        let ownParameters = types.nominalTypeParameterSymbols(for: symbol)
        let enclosingParameters = types.enclosingTypeParameterSymbols(for: symbol)
        let parameters = enclosingParameters + ownParameters
        let nominal = ClassType(
            classSymbol: symbol,
            args: ownParameters.map { .invariant(types.make(.typeParam(TypeParamType(symbol: $0)))) },
            enclosingTypeArgs: enclosingParameters.map { .invariant(types.make(.typeParam(TypeParamType(symbol: $0)))) },
            nullability: .nonNull
        )
        return (nominal, ownParameters, parameters)
    }
}

extension SymbolTable {
    /// Define a generated plugin declaration and immediately attach its owner.
    func defineSynthetic(
        _ kind: SymbolKind, _ name: InternedString, fqName: [InternedString], parent: SymbolID,
        visibility: Visibility = .public, additionalFlags: SymbolFlags = []
    ) -> SymbolID {
        let symbol = define(
            kind: kind, name: name, fqName: fqName, declSite: nil,
            visibility: visibility, flags: additionalFlags.union(.synthetic)
        )
        setParentSymbol(parent, for: symbol)
        return symbol
    }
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

/// Identity of a regular JAR at lookup time. This is a cache key, not a
/// signature, sandbox or promise that a trusted local caller will not mutate
/// the file again while a compilation is in progress.
private struct DynamicJvmPluginJarIdentity: Hashable {
    let flag: String
    let resolvedPath: String
    let sha256: String

    static func read(flag: String) -> Self? {
        let path = String(flag.dropFirst("-Xplugin=".count))
        // POSIX open receives a C string: reject embedded NUL before URL
        // normalization or a shorter path could be inspected accidentally.
        guard !path.isEmpty, !path.utf8.contains(0) else { return nil }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        // Inspect and read the same opened regular file. Nonblocking open
        // prevents a FIFO from stalling discovery; reject it before reading.
        let descriptor = open(resolved, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        guard descriptor >= 0 else { return nil }
        defer { _ = close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0,
              status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { return nil }
        guard let digest = FileFingerprint.sha256Hex(fileDescriptor: descriptor) else { return nil }
        return Self(flag: flag, resolvedPath: resolved, sha256: digest)
    }
}

final class DynamicJvmPluginCache: @unchecked Sendable {
    private struct Key: Hashable {
        let flags: [String]
        let jars: [DynamicJvmPluginJarIdentity]
    }

    private struct Descriptor {
        let jar: DynamicJvmPluginJarIdentity
        let inspection: JvmPluginInspectionResult
    }

    private let lock = NSLock()
    // Only immutable inspection data crosses compilation boundaries.
    private var entries: [Key: [Descriptor]] = [:]

    func plugins(
        for options: CompilerOptions, inspect: (String) throws -> JvmPluginInspectionResult,
        makePlugin: (String, JvmPluginInspectionResult, String) -> JvmCompilerPlugin = {
            JvmCompilerPlugin(jarPath: $0, descriptor: $1, fallbackIDPath: $2)
        }
    ) -> [any CompilerPlugin] {
        let builtins = CompilerPluginRegistry.builtins
        // A request flag is not authority to read or execute a JVM plugin.
        guard options.requestsDynamicJVMPlugins, options.allowDynamicJVMPlugins else { return builtins }
        let flags = options.frontendFlags.filter { $0.hasPrefix("-Xplugin=") || $0.hasPrefix("plugin:") }
        let descriptors = cachedDescriptors(flags: flags, inspect: inspect)
        let noArgID = NoArgPlugin().id
        var activeBuiltins = builtins
        var activeDescriptors = descriptors
        // Only an admitted, inspected canonical no-arg descriptor can replace
        // the builtin. Identical artifact requests have one synthesis owner;
        // retain legacy behavior for ambiguous distinct no-arg artifacts.
        if let first = descriptors.firstIndex(where: { $0.inspection.pluginId == noArgID }),
           descriptors.allSatisfy({
               $0.inspection.pluginId != noArgID ||
                   ($0.jar.resolvedPath == descriptors[first].jar.resolvedPath &&
                    $0.jar.sha256 == descriptors[first].jar.sha256)
           }) {
            activeBuiltins.removeAll { $0 is NoArgPlugin }
            activeDescriptors = descriptors.enumerated().compactMap { index, descriptor in
                index == first || descriptor.inspection.pluginId != noArgID ? descriptor : nil
            }
        }
        return activeBuiltins + activeDescriptors.map { descriptor -> any CompilerPlugin in
            let jar = descriptor.jar
            let originalPath = String(jar.flag.dropFirst("-Xplugin=".count))
            return makePlugin(jar.resolvedPath, descriptor.inspection, originalPath)
        }
    }

    private func cachedDescriptors(
        flags: [String], inspect: (String) throws -> JvmPluginInspectionResult
    ) -> [Descriptor] {
        lock.lock()
        defer { lock.unlock() }
        let jars = flags.filter { $0.hasPrefix("-Xplugin=") }.compactMap(DynamicJvmPluginJarIdentity.read(flag:))
        let key = Key(flags: flags, jars: jars)
        if let cached = entries[key] { return cached }

        // Keep only the latest content identity per flag sequence.
        entries = entries.filter { $0.key.flags != flags }
        var result: [Descriptor] = []
        for jar in jars {
            if let descriptor = try? inspect(jar.resolvedPath) {
                result.append(Descriptor(jar: jar, inspection: descriptor))
            }
        }
        // A trusted file can still change during inspection. Do not cache or
        // use a descriptor under an identity that no longer matches.
        guard flags.filter({ $0.hasPrefix("-Xplugin=") })
            .compactMap(DynamicJvmPluginJarIdentity.read(flag:)) == jars
        else { return [] }
        entries[key] = result
        return result
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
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

    private static let dynamicPluginsCache = DynamicJvmPluginCache()

    static func plugins(for options: CompilerOptions) -> [any CompilerPlugin] {
        dynamicPluginsCache.plugins(for: options, inspect: {
            try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: $0)
        })
    }

    static func clearDynamicPluginsCache() {
        dynamicPluginsCache.clear()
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
            lombokConfigSnapshot: options.lombokConfigSnapshot,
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
        for plugin in ctx.compilerPlugins() {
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
        for plugin in ctx.compilerPlugins() {
            plugin.applyPostInheritanceSemaTransform(pluginCtx)
        }
    }
}

extension CompilerPluginSemaContext {
    /// Share the existing serialization/Parcelize lookup order. Keep each
    /// interning and lookup on its original lazy fallback path.
    static func resolveExistingLibraryClass(
        fqName: [String], shortName: String, symbols: SymbolTable, interner: StringInterner
    ) -> SymbolID? {
        let internedFQ = fqName.map { interner.intern($0) }
        return symbols.lookup(fqName: internedFQ)
            ?? symbols.lookup(fqName: [interner.intern(shortName)])
            ?? symbols.lookupByShortName(interner.intern(shortName)).first(where: {
                let kind = symbols.symbol($0)?.kind
                return kind == .interface || kind == .class
            })
    }
}
