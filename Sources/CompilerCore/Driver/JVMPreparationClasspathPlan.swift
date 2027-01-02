import Foundation

/// Keeps classfile, catalog, parser and attachment details with their current
/// owners. The outer preparation phase controls when this plan is constructed,
/// attached, and injected; callers do not need concrete index or catalog types.
package struct JVMPreparationClasspathPlan {
    private let selectedCatalogDeclarations: [JVMStdlibCatalog.Declaration]?
    private let jdkClasspath: JVMJDKClasspath?

    package init(in ctx: CompilationContext) throws {
        let o = ctx.options
        var selectedCatalogDeclarations: [JVMStdlibCatalog.Declaration]?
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
            let selected = try JVMStdlibCatalog.selectedDeclarations(in: ctx)
            selectedCatalogDeclarations = selected
            let requiredJDKClasses = Set(selected.flatMap { $0.requiredJDKClasses ?? [] })
            jdkClasspath = try JVMJDKClasspath.prepare(for: ctx, requiredClasses: requiredJDKClasses)
        }
        self.selectedCatalogDeclarations = selectedCatalogDeclarations
        self.jdkClasspath = jdkClasspath
    }

    package func loadAndAttach(
        _ classpath: [String], lazilyInjecting lazyPaths: Set<String>,
        archiveCache: JVMClasspathArchiveCache?, in ctx: CompilationContext
    ) throws -> JVMPreparedClasspath {
        let source = sourceDeclarations(in: ctx)
        let stdlibRequiredLazyClassNames = try JVMStdlibCatalog.manifest().requiredLazyClassNames ?? []
        let imports = try JVMClasspathIndex.load(
            classpath, lazilyInjecting: lazyPaths,
            platformClassFiles: jdkClasspath?.classFiles ?? [],
            fallbackClassFiles: ctx.androidPreparation?.resources?.classFiles ?? [],
            lazyFallbackClassFiles: ctx.androidPreparation?.resources?.libraryClassFiles ?? [],
            sourcePackages: source.packages, sourceClassNames: source.classes,
            requiredLazyClassNames: (jdkClasspath?.requiredLazyClassNames ?? []).union(stdlibRequiredLazyClassNames),
            archiveCache: archiveCache
        )
        ctx.jvmImports = imports
        return JVMPreparedClasspath(imports: imports, selectedCatalogDeclarations: selectedCatalogDeclarations)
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

/// One loaded index, also installed in the context; declaration injection
/// retains the original order and happens outside the preparation catch.
package struct JVMPreparedClasspath {
    fileprivate let imports: JVMClasspathIndex
    fileprivate let selectedCatalogDeclarations: [JVMStdlibCatalog.Declaration]?

    package func inject(into ctx: CompilationContext) throws {
        if ctx.options.stdlibOnly {
            ctx.jvmRuntimeClassAliases = try JVMStdlibCatalog.manifest().runtimeClassAliases ?? [:]
            try JVMPreparationClasspathPlan.injectStdlibSources(ctx)
            try imports.injectJDKPathPlatformDeclarations(into: ctx)
        }
        try JVMStdlibCatalog.injectDeclarations(into: ctx, selected: selectedCatalogDeclarations)
        try imports.injectJDKPlatformDeclarations(into: ctx)
        try imports.injectJDKStreamPlatformDeclarations(into: ctx)
        try imports.inject(into: ctx)
    }
}

extension JVMPreparationClasspathPlan {
    package static func injectStdlibSources(_ ctx: CompilationContext) throws {
        // Like the Native injection entry, reject source production even when
        // a focused test calls this entry directly.
        if ProcessInfo.processInfo.environment["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] == "1" {
            ctx.diagnostics.error(
                "KSWIFTK-SOURCE-0104",
                "KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1 forbids JVM bundled stdlib source injection.",
                range: nil
            )
            throw CompilerPipelineError.loadError
        }
        let base = try JVMStdlibCatalog.resourceRoot()
        let directory = base.appendingPathComponent("jvm/kotlin")
        let platform = try JVMStdlibCatalog.platformImplementationSources(at: directory)
        let manifest = try JVMStdlibCatalog.manifest()
        let facades = try manifest.producerCommonSourceFacades()
        for relativePath in manifest.commonSources {
            let source = try JVMStdlibCatalog.read(relativePath, commonSource: true)
            if relativePath.hasSuffix(BundledStdlibTemplate.fileSuffix) {
                for output in try BundledStdlibTemplate.expand(source, at: relativePath, platform: .jvm) {
                    let path = base.appendingPathComponent(output.relativePath + ".kt").path
                    guard !ctx.sourceManager.containsFile(path: path) else {
                        throw JVMFrontendError(message: "Duplicate JVM stdlib implementation path: " + output.relativePath)
                    }
                    let file = ctx.sourceManager.addFile(path: path, contents: output.contents, origin: .user)
                    ctx.jvmStdlibProducerFacades[file] = facades[relativePath]
                }
            } else {
                let path = base.appendingPathComponent(relativePath).path
                let file = ctx.sourceManager.addFile(path: path, contents: source, origin: .user)
                ctx.jvmStdlibProducerFacades[file] = facades[relativePath]
            }
        }
        for source in platform {
            guard !ctx.sourceManager.containsFile(path: source.path) else {
                throw JVMFrontendError(message: "Duplicate JVM stdlib implementation path: " + source.path)
            }
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .user)
        }
    }
}
