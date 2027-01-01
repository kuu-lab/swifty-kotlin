import Foundation

/// Only JVM-specific support declarations are injected. Native stdlib bodies
/// and Native KIR/ABI lowerings never participate in this route.
final class JVMPreparationPhase: CompilerPhase {
    static let name = "JVMPreparation"
    static let consolePath = "<kswiftk-jvm>/console.kt"

    let archiveCache: JVMClasspathArchiveCache?
    private let runtimeJarProvider: (any JVMRuntimeJarProviding)?

    init(archiveCache: JVMClasspathArchiveCache? = nil, runtimeJarProvider: (any JVMRuntimeJarProviding)? = nil) {
        self.archiveCache = archiveCache
        self.runtimeJarProvider = runtimeJarProvider
    }

    func run(_ ctx: CompilationContext) throws {
        let o = ctx.options
        let hasUnsupportedRuntimeFlags = o.runtimeFlags.contains { flag in
            guard flag.hasPrefix("assertions=") else { return true }
            return AssertionsMode(rawValue: String(flag.dropFirst("assertions=".count))) == nil
        }
        let supportsOptimization = o.optLevel == .O0 ||
            (o.optLevel == .O2 && !o.stdlibOnly && (o.emit == .jvmClass || o.emit == .jvmJar))
        guard (!o.inputs.isEmpty || o.stdlibOnly), o.stdlibLibraryPath == nil,
              o.searchPaths.isEmpty, o.libraryPaths.isEmpty, o.linkLibraries.isEmpty,
              o.entryPointFQName == nil, o.incrementalCachePath == nil,
              o.frontendFlags.allSatisfy({
                  $0 == "time-phases" || $0 == "no-incremental" || $0 == "full-value-classes"
                      || $0 == "sema-parallel" || $0 == "sema-serial"
                      || $0.hasPrefix("jobs=")
                      || $0 == CompilerOptions.legacyNonExhaustiveWhenFlag
              }),
              o.irFlags.isEmpty, !hasUnsupportedRuntimeFlags, supportsOptimization,
              !o.debugInfo, o.target == .hostDefault(),
              !ctx.sourceManager.containsFile(path: Self.consolePath) else {
            ctx.diagnostics.error("KSWIFTK-JVM-0001", "JVM requires source files and does not support Native libraries/target triples, custom entry points, incremental compilation, unsupported optimization levels, debug info or unsupported feature flags.", range: nil)
            return
        }
        let imports: JVMClasspathIndex
        var selectedCatalogDeclarations: [JVMStdlibCatalog.Declaration]?
        do {
            var classpath = o.jvmClasspath
            var lazyPaths: Set<String> = []
            var jdkClasspath: JVMJDKClasspath?
            if o.stdlibOnly {
                let manifest = try JVMStdlibCatalog.manifest()
                let common = Set(manifest.commonSources)
                let classes = Set(manifest.declarations.filter { $0.commonSource == true && common.contains($0.path) }
                    .flatMap { $0.requiredJDKClasses ?? [] })
                if !classes.isEmpty {
                    jdkClasspath = try JVMJDKClasspath.prepare(for: ctx, requiredClasses: classes)
                }
            } else if o.emit == .jvmClass || o.emit == .jvmJar {
                lazyPaths.formUnion(o.jvmClasspath.map {
                    URL(fileURLWithPath: $0).standardizedFileURL.path
                })
                let selected = try JVMStdlibCatalog.selectedDeclarations(in: ctx)
                selectedCatalogDeclarations = selected
                let requiredJDKClasses = Set(selected.flatMap { $0.requiredJDKClasses ?? [] })
                jdkClasspath = try JVMJDKClasspath.prepare(for: ctx, requiredClasses: requiredJDKClasses)
            }
            let libraries = o.emit == .dex || o.emit == .apk
                ? try AndroidBuildInputs.resolveLibraries(o.android)
                : nil
            if o.emit == .apk, o.android.resourcePath != nil || libraries != nil {
                let toolchain = try AndroidSDKLocator.locate(
                    sdkPath: o.android.sdkPath, buildToolsVersion: o.android.buildToolsVersion,
                    compileSdk: o.android.compileSdk
                )
                let resources = try AndroidResourceLink.prepare(
                    options: o.android, toolchain: toolchain, libraries: libraries, phaseTimer: ctx.phaseTimer
                )
                ctx.androidPreparation = AndroidPreparationAttachment(resources: resources)
            }
            if o.emit == .dex || o.emit == .apk {
                // The Android framework resolves like any other classpath
                // dependency so `android.*` types are visible to Sema. The
                // same jar later serves as the d8 --lib bootclasspath. Its
                // classes are injected lazily: only the subset reachable
                // from user sources gets a Kotlin stub, since eagerly
                // importing thousands of framework classes exhausts the
                // symbol table.
                let androidJar = try ctx.androidPreparation?.resources?.androidJarPath ?? AndroidSDKLocator.androidJarPath(
                    sdkPath: o.android.sdkPath,
                    compileSdk: o.android.compileSdk
                )
                let standardized = URL(fileURLWithPath: androidJar).standardizedFileURL.path
                lazyPaths.insert(standardized)
                if !classpath.contains(where: {
                    URL(fileURLWithPath: $0).standardizedFileURL.path == standardized
                }) {
                    classpath.append(androidJar)
                }
                // Library and Java-source jars resolve lazily as well: an app's
                // runtime closure (Compose is ~100 jars) is far larger than
                // what its sources reference.
                let inputs = try AndroidBuildInputs.prepare(
                    runtimeJarProvider: runtimeJarProvider,
                    options: o, androidJarPath: androidJar, libraries: libraries,
                    resourceClassFiles: ctx.androidPreparation?.javaResourceClassFiles ?? [],
                    phaseTimer: ctx.phaseTimer
                )
                ctx.androidPreparation = AndroidPreparationAttachment(
                    resources: ctx.androidPreparation?.resources, inputs: inputs
                )
                for jar in inputs.dexJars {
                    lazyPaths.insert(URL(fileURLWithPath: jar).standardizedFileURL.path)
                    classpath.append(jar)
                }
            }
            let source = sourceDeclarations(in: ctx)
            let stdlibRequiredLazyClassNames = try JVMStdlibCatalog.manifest().requiredLazyClassNames ?? []
            imports = try JVMClasspathIndex.load(
                classpath, lazilyInjecting: lazyPaths,
                platformClassFiles: jdkClasspath?.classFiles ?? [],
                fallbackClassFiles: ctx.androidPreparation?.resources?.classFiles ?? [],
                lazyFallbackClassFiles: ctx.androidPreparation?.resources?.libraryClassFiles ?? [],
                sourcePackages: source.packages, sourceClassNames: source.classes,
                requiredLazyClassNames: (jdkClasspath?.requiredLazyClassNames ?? []).union(stdlibRequiredLazyClassNames),
                archiveCache: archiveCache
            )
            ctx.jvmImports = imports
        } catch let error as AndroidSDKError {
            ctx.diagnostics.error("KSWIFTK-ANDROID-0001", error.description, range: nil)
            return
        } catch let error as AndroidPackagingError {
            ctx.diagnostics.error("KSWIFTK-ANDROID-0002", error.description, range: nil)
            return
        } catch let error as MavenResolutionError {
            ctx.diagnostics.error("KSWIFTK-ANDROID-0003", "Cannot resolve Android dependencies: \(error.description)", range: nil)
            return
        } catch {
            ctx.diagnostics.error("KSWIFTK-JVM-0003", "Cannot read JVM classpath: \(error)", range: nil)
            return
        }
        if o.stdlibOnly {
            ctx.jvmRuntimeClassAliases = try JVMStdlibCatalog.manifest().runtimeClassAliases ?? [:]
            try injectJVMStdlibSources(ctx)
            try imports.injectJDKPathPlatformDeclarations(into: ctx)
        }
        try JVMStdlibCatalog.injectDeclarations(into: ctx, selected: selectedCatalogDeclarations)
        try imports.injectJDKPlatformDeclarations(into: ctx)
        try imports.injectJDKStreamPlatformDeclarations(into: ctx)
        try imports.inject(into: ctx)
    }

    private func sourceDeclarations(in ctx: CompilationContext) -> (packages: Set<String>, classes: Set<String>) {
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        var packages: Set<String> = []
        var classes: Set<String> = []
        for file in ctx.sourceManager.fileIDs() where ctx.sourceManager.origin(of: file) == .user {
            let tokens = KotlinLexer(file: file, source: ctx.sourceManager.contents(of: file),
                                     interner: interner, diagnostics: diagnostics).lexAll()
            let (syntax, root) = KotlinParser(tokens: tokens, interner: interner, diagnostics: diagnostics).parseFile()
            let builder = BuildASTPhase()
            let children = syntax.children(of: root).compactMap { child -> NodeID? in
                guard case let .node(node) = child else { return nil }
                return node
            }
            let packageHeader = children.first { syntax.node($0).kind == .packageHeader }
            let package = packageHeader.map {
                builder.extractQualifiedPath(from: $0, in: syntax, interner: interner, isPackageHeader: true)
                    .map { interner.resolve($0) }.joined(separator: "/")
            } ?? ""
            packages.insert(package)
            func collect(_ node: NodeID, prefix: String) {
                switch syntax.node(node).kind {
                case .classDecl, .interfaceDecl, .objectDecl:
                    let name = interner.resolve(builder.declarationName(from: node, in: syntax, interner: interner))
                    guard !name.isEmpty else { return }
                    let binaryName = prefix + name
                    classes.insert(binaryName)
                    for case let .node(body) in syntax.children(of: node) where syntax.node(body).kind == .block {
                        for case let .node(child) in syntax.children(of: body) {
                            collect(child, prefix: binaryName + "$")
                        }
                    }
                default: break
                }
            }
            for node in children { collect(node, prefix: package.isEmpty ? "" : package + "/") }
        }
        return (packages, classes)
    }
}

final class JVMFrontendPhase: CompilerPhase {
    static let name = "JVMFrontend"

    func run(_ ctx: CompilationContext) throws {
        do {
            // Recursive AST emission needs the same stack headroom as Native KIR
            // lowering, including when invoked from a cooperative-pool thread.
            let work = JVMFrontendWork(context: ctx)
            ctx.jvmProgram = try LargeStackExecutor.run { try work.build() }
        } catch let error as JVMFrontendError {
            ctx.diagnostics.error("KSWIFTK-JVM-0001", error.message, range: error.range)
        }
    }
}

/// The phase exclusively owns the context until the large-stack worker joins.
private final class JVMFrontendWork: @unchecked Sendable {
    let context: CompilationContext
    init(context: CompilationContext) { self.context = context }
    func build() throws -> JVMProgram { try JVMProgramBuilder(context: context).build() }
}
