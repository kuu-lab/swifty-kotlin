import Foundation

/// A phase owns its key and value type. Distinct keys can store the same
/// value type without sharing a slot on the compilation context.
package protocol CompilationAttachmentKey {
    associatedtype Value
}

/// Concurrency model:
/// mutable context fields are written on the main pipeline thread between phases,
/// while parallel phase workers operate on per-phase local data.
public final class CompilationContext: @unchecked Sendable {
    public let options: CompilerOptions
    public let sourceManager: SourceManager
    public let diagnostics: DiagnosticEngine
    public let interner: StringInterner

    private let compilerPluginLock = NSLock()
    private var activeCompilerPlugins: [any CompilerPlugin]?

    private var suppliedTokens: [Token]?
    public private(set) var tokensByFile: [(FileID, [Token])] = []
    public var tokens: [Token] {
        suppliedTokens ?? tokensByFile.flatMap { _, tokens in
            tokens.dropLast(tokens.last?.kind == .eof ? 1 : 0)
        }
    }

    public private(set) var syntaxTrees: [(FileID, SyntaxArena, NodeID)] = []
    public var syntaxTree: SyntaxArena? { syntaxTrees.first?.1 }
    public var syntaxTreeRoot: NodeID { syntaxTrees.first?.2 ?? NodeID() }
    public internal(set) var ast: ASTModule?
    public internal(set) var sema: SemaModule?
    public internal(set) var kir: KIRModule?
    private var attachments: [ObjectIdentifier: Any] = [:]
    var stdlibSemaSnapshot: StdlibSemaSnapshot?
    var jvmImports: (any JVMClasspathAttachment)?
    /// Injected JVM declarations eligible for the legacy text operation planner.
    package var jvmTextOperationFallbackFiles: Set<FileID> = []
    var jvmStdlibDeclarationFiles: Set<FileID> = []
    /// Explicit facade and residual member bindings captured on actual catalog
    /// injection. Do not reconstruct ownership from virtual source filenames.
    var jvmTextLibraryBindings: [FileID: JVMTextLibrarySourceBinding] = [:]
    /// Injected declaration files whose accessor bodies are owned by a runtime facade.
    package var externalJVMFacadeFiles: Set<FileID> = []
    /// Manifest-owned JVM facade for each injected common producer file.
    var jvmStdlibProducerFacades: [FileID: String] = [:]
    /// Residual-stdlib declaration files excluded from the stdlib jar build
    /// whose non-inline helpers are emitted directly into consumer bytecode.
    var jvmConsumerEmittedStdlibFiles: Set<FileID> = []
    var deferredJVMInlineBodies: [DeclID: JVMInlineBodySyntax] = [:]
    var jvmRuntimeClassAliases: [String: String] = [:]
    /// Synthetic JDK platform declarations registered before classpath import.
    /// Kept separate from catalog ownership and ordinary imported stubs.
    var jvmJDKPlatformDeclarationFiles: Set<FileID> = []
    /// Actual authored catalog FileID for each explicitly linked JDK nominal.
    var jvmCatalogJDKNominalFiles: [String: FileID] = [:]
    /// Authored Kotlin nominal signature ownership captured by catalog injection.
    var jvmCatalogAuthoredMemberSignatureOwners: [FileID: Set<[String]>] = [:]
    package var androidPreparation: AndroidPreparationAttachment?
    /// Generated app and library R classes selected by the JVM classpath.
    /// Both compilation and packaging use that single precedence decision.
    package var androidResourceClassFiles: [(String, Data)] {
        jvmImports?.fallbackClassFiles ?? []
    }

    /// Classfile entry names (`a/b/C.class`) of the classpath stubs injected
    /// for Sema (`<kswiftk-jvm-import>` sources). Android packaging excludes
    /// them from DEX output so the real android.jar/JDK implementations are
    /// what actually run.
    public var jvmImportedClassFileNames: Set<String> {
        Set(jvmImports?.classes.keys.map { $0 + ".class" } ?? [])
    }
    var jvmSemaImports: (any JVMSemaClasspathAttachment)? { jvmImports }

    /// Bundled JVM and eager JDK declarations need early nominal headers,
    /// as do the real classfile-backed coroutine imports. Keep the caller's
    /// AST file order unchanged; no source path supplies this authority.
    func needsEarlyJVMNominalHeaders(for file: FileID) -> Bool {
        jvmStdlibDeclarationFiles.contains(file) || jvmJDKPlatformDeclarationFiles.contains(file)
            || jvmSemaImports?.needsEarlyNominalHeader(file: file) == true
    }

    public private(set) var generatedObjectPaths: [String] = []
    public var generatedObjectPath: String? { generatedObjectPaths.first }
    public internal(set) var generatedLLVMIRPath: String?

    public internal(set) var incrementalCache: IncrementalCompilationCache?

    /// `nil` means full build (all files).
    public internal(set) var incrementalRecompileSet: Set<String>?

    /// Present only when file-level frontend reuse is safe for this invocation.
    public internal(set) var incrementalFrontendState: IncrementalFrontendState?

    /// True when the driver restored the requested output from the incremental
    /// cache and intentionally skipped the remaining pipeline phases.
    public internal(set) var incrementalOutputRestored = false

    /// Non-nil when the `time-phases` frontend flag is active.
    public internal(set) var phaseTimer: PhaseTimer?

    /// KUU-3779: counters collected inside `TypeCheckSemaPhase`'s `type-check`
    /// sub-phase while `time-phases` is active; printed after the phase summary.
    var typeCheckAttribution: TypeCheckAttribution?

    /// Expect/actual pairs linked while the actual member still carried a
    /// header placeholder type (`Any`/`Any?` because its annotation was omitted
    /// and the real type is inferred). `TypeCheckSemaPhase` re-verifies them
    /// once body type checking has published the inferred types (KUU-3921).
    var deferredExpectActualTypePairs: [(expect: SymbolID, actual: SymbolID)] = []

    public init(
        options: CompilerOptions,
        sourceManager: SourceManager,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        self.options = options
        self.sourceManager = sourceManager
        self.diagnostics = diagnostics
        self.interner = interner
        if options.requestsDynamicJVMPlugins, !options.allowDynamicJVMPlugins {
            diagnostics.error("KSWIFTK-PLUGIN-0002", "Dynamic JVM compiler plugins require explicit trusted-host opt-in.", range: nil)
        }
    }

    /// One plugin instance/plan box per context, shared through Sema and lowering.
    /// The loader is injected by local tests; normal callers use the immutable
    /// descriptor cache and instantiate a fresh set once for this compilation.
    func compilerPlugins(
        using load: (CompilerOptions) -> [any CompilerPlugin] = { CompilerPluginRegistry.plugins(for: $0) }
    ) -> [any CompilerPlugin] {
        compilerPluginLock.lock()
        defer { compilerPluginLock.unlock() }
        if let activeCompilerPlugins { return activeCompilerPlugins }
        let plugins = load(options)
        activeCompilerPlugins = plugins
        return plugins
    }

    public var isIncremental: Bool {
        incrementalCache != nil
    }

    public func needsRecompilation(path: String) -> Bool {
        guard let recompileSet = incrementalRecompileSet else {
            return true
        }
        return recompileSet.contains(path)
    }

    public func needsRecompilation(fileID: FileID) -> Bool {
        needsRecompilation(path: sourceManager.path(of: fileID))
    }

    public var frontendJobs: Int {
        options.frontendJobs
    }

    package subscript<Key: CompilationAttachmentKey>(attachment key: Key.Type) -> Key.Value? {
        get { attachments[ObjectIdentifier(key)] as? Key.Value }
        set { attachments[ObjectIdentifier(key)] = newValue }
    }

    public func storeLexResults(allTokens: [Token], tokensByFile: [(FileID, [Token])]) {
        suppliedTokens = allTokens
        self.tokensByFile = tokensByFile
    }

    func storeLexResults(tokensByFile: [(FileID, [Token])]) {
        suppliedTokens = nil
        self.tokensByFile = tokensByFile
    }

    public func storeSyntaxTrees(_ syntaxTrees: [(FileID, SyntaxArena, NodeID)]) {
        self.syntaxTrees = syntaxTrees
    }

    public func storeFallbackSyntaxTree(fileID: FileID, arena: SyntaxArena, root: NodeID) {
        storeSyntaxTrees([(fileID, arena, root)])
    }

    public func storeAST(_ ast: ASTModule) {
        self.ast = ast
    }

    public func storeSema(_ sema: SemaModule) {
        self.sema = sema
    }

    public func storeKIR(_ kir: KIRModule) {
        self.kir = kir
    }

    public func storeGeneratedObjectPath(_ path: String) {
        storeGeneratedObjectPaths([path])
    }

    public func storeGeneratedObjectPaths(_ paths: [String]) {
        generatedObjectPaths = paths
    }

    public func storeGeneratedLLVMIRPath(_ path: String) {
        generatedLLVMIRPath = path
    }

    public func installIncrementalCache(_ cache: IncrementalCompilationCache) {
        incrementalCache = cache
    }

    public func setIncrementalRecompileSet(_ recompileSet: Set<String>?) {
        incrementalRecompileSet = recompileSet
    }

    public func installIncrementalFrontendState(_ state: IncrementalFrontendState) {
        incrementalFrontendState = state
    }

    public func markIncrementalOutputRestored() {
        incrementalOutputRestored = true
    }

    public func installPhaseTimer(_ timer: PhaseTimer) {
        phaseTimer = timer
    }
}
