@testable import CompilerCore
import Foundation
import Testing

func makeSemaModule(
    symbols: SymbolTable = SymbolTable(),
    types: TypeSystem = TypeSystem(),
    bindings: BindingTable = BindingTable(),
    diagnostics: DiagnosticEngine = DiagnosticEngine()
) -> (ctx: SemaModule, symbols: SymbolTable, types: TypeSystem, interner: StringInterner) {
    let ctx = SemaModule(
        symbols: symbols,
        types: types,
        bindings: bindings,
        diagnostics: diagnostics
    )
    return (ctx, symbols, types, StringInterner())
}

func defaultTargetTriple() -> TargetTriple {
    TargetTriple.hostDefault()
}

/// Shared test contexts are stdlib-free by default. An explicit library path
/// selects that artifact; allowing the process default only affects tests
/// that also opt in with `includeStdlib: true`.
func makeCompilationContext(
    inputs: [String],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    outputPath: String? = nil,
    searchPaths: [String] = [],
    irFlags: [String] = [],
    frontendFlags: [String] = [],
    includeStdlib: Bool = false,
    interner: StringInterner? = nil,
    diagnostics: DiagnosticEngine? = nil,
    stdlibOnly: Bool = false,
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = false,
    jvmTarget: JVMTarget? = nil,
    target: TargetTriple = defaultTargetTriple(),
    reuseBundledStdlib: Bool = false,
    skipsDeclaredBundledBodies: Bool = false,
    timing: PhaseTimer? = nil,
    allowDynamicJVMPlugins: Bool = false
) -> CompilationContext {
    let destination = outputPath ?? FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .path
    var options = CompilerOptions(
        moduleName: moduleName,
        inputs: inputs,
        outputPath: destination,
        emit: emit,
        searchPaths: searchPaths,
        target: target,
        frontendFlags: frontendFlags,
        irFlags: irFlags,
        includeStdlib: includeStdlib,
        stdlibOnly: stdlibOnly,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        allowDynamicJVMPlugins: allowDynamicJVMPlugins
    )
    if let jvmTarget {
        options.jvmTarget = jvmTarget
    }
    if reuseBundledStdlib, interner == nil, diagnostics == nil {
        var snapshotOptions = options
        snapshotOptions.skipsDeclaredBundledBodies = skipsDeclaredBundledBodies
        if let context = StdlibSemaSnapshot.makeContext(options: snapshotOptions, timing: timing) {
            if let timing { context.installPhaseTimer(timing) }
            return context
        }
    } else {
        withSubPhaseTiming(
            reuseBundledStdlib ? "snapshot.customState" : "snapshot.notRequested", timer: timing
        ) {}
    }
    let context = CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: diagnostics ?? DiagnosticEngine(),
        interner: interner ?? StringInterner()
    )
    if let timing { context.installPhaseTimer(timing) }
    return context
}

/// Explicit source-only fixtures select authored resource paths, not arbitrary
/// disk paths. No full stdlib, default artifact or snapshot can be requested
/// through this overload.
enum ScopedBundledStdlibError: Error, Equatable {
    case emptySelection
    case invalidPath(String)
    case duplicatePath(String)
    case missingPath(String)
    case inputPathCollision(String)
    case mixedStdlibConfiguration
}

private enum ScopedBundledStdlib {
    // Use the same cached native catalog as the regular bundled loader.
    // Wasm has a distinct source set; cache its real loader result once.
    static let nativeByPath = byPath(BundledStdlib.bundledStdlibSources())
    static let wasmByPath = Result {
        byPath(try BundledStdlib.collectBundledStdlibSources(forWasmTarget: true))
    }

    private static func byPath(_ sources: [(path: String, contents: Data)]) -> [String: Data] {
        Dictionary(uniqueKeysWithValues: sources.map { ($0.path, $0.contents) })
    }

    static func select(_ paths: [String], target: TargetTriple) throws -> [(path: String, contents: Data)] {
        guard !paths.isEmpty else { throw ScopedBundledStdlibError.emptySelection }
        var requested: Set<String> = []
        for path in paths {
            let components = path.split(separator: "/", omittingEmptySubsequences: false)
            guard path.hasSuffix(".kt"), !path.contains("\\"), !path.contains("\0"),
                  !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
            else { throw ScopedBundledStdlibError.invalidPath(path) }
            guard requested.insert(path).inserted else { throw ScopedBundledStdlibError.duplicatePath(path) }
        }
        let catalog = target.isWasm ? try wasmByPath.get() : nativeByPath
        return try paths.sorted().map { relative in
            let path = "__bundled_\(relative)"
            guard let contents = catalog[path] else { throw ScopedBundledStdlibError.missingPath(relative) }
            return (path, contents)
        }
    }
}

private let foundationBundledStdlibFiles = ["kotlin/Annotation.kt", "kotlin/internal/Annotations.kt"]

func withFoundationBundledStdlibFiles(_ files: [String]) -> [String] {
    files + foundationBundledStdlibFiles.filter { !files.contains($0) }
}

func addBundledStdlibSources(
    _ files: [String], to manager: SourceManager, target: TargetTriple = defaultTargetTriple()
) throws {
    for source in try ScopedBundledStdlib.select(withFoundationBundledStdlibFiles(files), target: target) {
        _ = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
    }
}

func makeCompilationContext(
    inputs: [String],
    bundledStdlibFiles: [String],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    searchPaths: [String] = [],
    frontendFlags: [String] = [],
    target: TargetTriple = defaultTargetTriple(),
    timing: PhaseTimer? = nil
) throws -> CompilationContext {
    if let collision = inputs.first(where: { $0.hasPrefix("__bundled_") }) {
        throw ScopedBundledStdlibError.inputPathCollision(collision)
    }
    let sources = try ScopedBundledStdlib.select(bundledStdlibFiles, target: target)
    let ctx = makeCompilationContext(
        inputs: inputs, moduleName: moduleName, emit: emit,
        searchPaths: searchPaths, frontendFlags: frontendFlags, includeStdlib: false,
        allowDefaultStdlibLibrary: false, target: target, timing: timing
    )
    // The actual bundled loader uses sorted virtual paths; register those
    // before any user source, including input paths loaded by LoadSources.
    for source in sources {
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
    }
    return ctx
}

private func withTestPhase(_ name: String, timing: PhaseTimer?, _ body: () throws -> Void) rethrows {
    timing?.beginPhase(name)
    defer { timing?.endPhase() }
    try body()
}

func runFrontend(_ ctx: CompilationContext, timing: PhaseTimer? = nil) throws {
    try withTestPhase("TestSema.frontend", timing: timing) {
        try runFrontendSyntaxPhases(ctx, timing: timing)
    }
}

func runSema(_ ctx: CompilationContext, timing: PhaseTimer? = nil) throws {
    try runFrontend(ctx, timing: timing)
    try withTestPhase("TestSema.sema", timing: timing) { try SemaPhase().run(ctx) }
}

func semaDiagnosticsFromTemporarySource(_ source: String) throws -> [Diagnostic] {
    var diagnostics: [Diagnostic] = []
    try withTemporaryFile(contents: source) { path in
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try runSema(ctx)
        diagnostics = ctx.diagnostics.diagnostics
    }
    return diagnostics
}

func runToKIR(_ ctx: CompilationContext, timing: PhaseTimer? = nil) throws {
    try runSema(ctx, timing: timing)
    try withTestPhase("TestSema.buildKIR", timing: timing) { try BuildKIRPhase().run(ctx) }
}

func runToLowering(_ ctx: CompilationContext, timing: PhaseTimer? = nil) throws {
    try runToKIR(ctx, timing: timing)
    try withTestPhase("TestSema.lowering", timing: timing) { try LoweringPhase().run(ctx) }
}

func makeContextFromSource(
    _ source: String,
    moduleName: String = "TestModule",
    frontendFlags: [String] = [],
    emit: EmitMode = .kirDump,
    includeStdlib: Bool = false,
    allowDefaultStdlibLibrary: Bool = false
) -> CompilationContext {
    let fakePath = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".kt").path
    let ctx = makeCompilationContext(
        inputs: [fakePath],
        moduleName: moduleName,
        emit: emit,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
    )
    _ = ctx.sourceManager.addFile(path: fakePath, contents: Data(source.utf8))
    return ctx
}

func semaDiagnosticsFromVirtualSource(_ source: String) throws -> [Diagnostic] {
    let ctx = makeContextFromSource(source, includeStdlib: false, allowDefaultStdlibLibrary: false)
    try runSema(ctx)
    return ctx.diagnostics.diagnostics
}

func makeContextFromSources(
    _ sources: [String],
    moduleName: String = "TestModule",
    includeStdlib: Bool = false,
    allowDefaultStdlibLibrary: Bool = false
) -> CompilationContext {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    let fakePaths = sources.indices.map { index in
        tempDir.appendingPathComponent("input\(index).kt").path
    }
    let ctx = makeCompilationContext(
        inputs: fakePaths,
        moduleName: moduleName,
        includeStdlib: includeStdlib,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
    )
    for (path, source) in zip(fakePaths, sources) {
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
    }
    return ctx
}

func makeBoundIdentityContext(_ source: String) -> CompilationContext {
    let path = "/virtual/bound-identity.kt"
    let context = makeCompilationContext(
        inputs: [path],
        includeStdlib: false,
        allowDefaultStdlibLibrary: false
    )
    _ = context.sourceManager.addFile(path: path, contents: .init(source.utf8))
    return context
}

func makeKIRContext(
    moduleName: String = "KIRTest",
    interner: StringInterner,
    sema: SemaModule? = nil,
    diagnostics: DiagnosticEngine = DiagnosticEngine()
) -> KIRContext {
    let ctx = makeCompilationContext(
        inputs: [],
        moduleName: moduleName,
        includeStdlib: true,
        interner: interner,
        diagnostics: diagnostics,
        allowDefaultStdlibLibrary: false
    )
    return makeKIRContext(from: ctx, sema: sema)
}

func makeKIRContext(from context: CompilationContext, sema: SemaModule? = nil) -> KIRContext {
    KIRContext(
        diagnostics: context.diagnostics,
        options: context.options,
        interner: context.interner,
        sema: sema ?? context.sema
    )
}

@discardableResult
func runLowering(
    module: KIRModule,
    interner: StringInterner,
    moduleName: String,
    emit: EmitMode = .kirDump,
    sema: SemaModule? = nil,
    diagnostics: DiagnosticEngine = DiagnosticEngine(),
    expecting expected: [ExpectedDiagnostic] = [],
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> CompilationContext {
    let ctx = makeCompilationContext(
        inputs: [],
        moduleName: moduleName,
        emit: emit,
        includeStdlib: true,
        interner: interner,
        diagnostics: diagnostics,
        allowDefaultStdlibLibrary: false
    )
    ctx.kir = module
    ctx.sema = sema
    try LoweringPhase().run(ctx)
    assertExpectedDiagnostics(expected, in: ctx, sourceLocation: sourceLocation)
    return ctx
}
