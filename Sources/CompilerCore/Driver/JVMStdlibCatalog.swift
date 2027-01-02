import Foundation

package enum JVMStdlibCatalog {
    private static let rangeFunctionIdentifiers: Set<String> = ["reversed", "step", "contains", "all"]
    private static let rangeTypeIdentifiers: Set<String> = ["ClosedRange", "IntRange", "LongRange", "CharRange", "IntProgression", "LongProgression", "CharProgression"]

    struct Manifest: Decodable, Sendable {
        let schemaVersion: Int
        let commonSources: [String]
        let requiredLazyClassNames: Set<String>?
        let runtimeClassAliases: [String: String]?
        let declarations: [Declaration]

        /// Only real common producer units inherit consumer ABI ownership.
        /// Multiple declaration entries for one source must agree on its facade.
        func producerCommonSourceFacades() throws -> [String: String] {
            let producerPaths = Set(commonSources)
            var facades: [String: String] = [:]
            for declaration in declarations where declaration.commonSource == true
                && producerPaths.contains(declaration.path) {
                guard let facade = declaration.runtimeFacade else { continue }
                if let previous = facades[declaration.path], previous != facade {
                    throw JVMFrontendError(message: "Conflicting JVM stdlib producer facades for " + declaration.path)
                }
                facades[declaration.path] = facade
            }
            return facades
        }
    }
    enum ConsumerCapability: String, Decodable, Sendable {
        case kotlinPath
    }

    enum ConsumerProjection: String, Decodable, Sendable {
        case callableReferenceArities
    }

    struct Declaration: Decodable, Sendable {
        let path: String
        let virtualPath: String
        let excludeFromStdlibBuild: Bool
        /// Legacy function owner only; unlike runtimeFacade, this does not
        /// register the declaration's inline bodies or properties.
        let legacyFunctionFacade: String?
        /// An exact source function's facade can differ from its declaration
        /// group's runtime or legacy function facade (e.g. Sequence.toMap).
        let legacyFunctionFacadeOverrides: [String: String]?
        let legacyTextLibraryBinding: JVMTextLibrarySourceBinding.LegacyMembers?
        let commonSource: Bool?
        let consumerProjection: ConsumerProjection?
        let runtimeFacade: String?
        let companionSingletonField: JVMTextLibrarySourceBinding.CompanionSingletonField?
        /// This declaration may use the legacy text operation table when no facade applies.
        let textOperationFallback: Bool?
        /// The producer supplies ordinary public facade methods for the
        /// inline declarations in this file, not just inline bodies.
        let publicInlineFacadeReferences: Bool?
        let onlyForStdlibBuild: Bool?
        let appendForConsumers: String?
        let consumerIdentifiers: Set<String>?
        /// Exact JDK classfiles needed by the selected declaration's source body.
        let requiredJDKClasses: Set<String>?
        let authoredFacadeMethods: Set<String>?
        /// Optional library availability is declared by the catalog, never
        /// inferred from the declaration's physical or virtual filename.
        let consumerCapability: ConsumerCapability?

        func isAvailableToConsumer(usesKotlinPath: Bool) -> Bool {
            switch consumerCapability {
            case .kotlinPath: usesKotlinPath
            case nil: true
            }
        }
        /// The legacy visitor records only the inline function body for these
        /// consumer declaration files; an explicit facade remains independent.
        let legacyInlineBodyOnly: Bool?
        /// Binary JDK owners whose declaration contract is authored in this
        /// catalog entry rather than generated from the platform classfile.
        let jdkNominalBindings: [String]?
        /// Exact Kotlin nominal owners whose authored signatures are retained
        /// when matching their existing JVM classfile methods.
        let preserveAuthoredMemberSignaturesFor: Set<[String]>?

        var textLibraryBinding: JVMTextLibrarySourceBinding? {
            let inlineBodyOnly = excludeFromStdlibBuild && legacyInlineBodyOnly == true
            guard runtimeFacade != nil || legacyFunctionFacade != nil
                || legacyTextLibraryBinding != nil || companionSingletonField != nil || inlineBodyOnly else { return nil }
            return JVMTextLibrarySourceBinding(
                companionSingletonField: companionSingletonField,
                runtimeFacade: runtimeFacade, legacyFunctionFacade: legacyFunctionFacade,
                legacyFunctionFacadeOverrides: legacyFunctionFacadeOverrides,
                legacyTextLibraryBinding: legacyTextLibraryBinding, inlineBodyOnly: inlineBodyOnly,
                publicInlineFacadeReferences: publicInlineFacadeReferences == true
            )
        }
    }
    static func resourceRoot() throws -> URL {
        do {
            return try BundledStdlib.stdlibResourceRoot()
        } catch {
            throw JVMFrontendError(message: "Missing JVM stdlib resources.")
        }
    }
    static func manifest() throws -> Manifest {
        try bundledManifest.get()
    }

    // The CompilerCore resource root is fixed for the process. Use the same decoded catalog for
    // declaration injection and code emission, including callable references.
    private static let bundledManifest: Result<Manifest, Error> = Result {
        let root = try resourceRoot().appendingPathComponent("jvm")
        return try decodeManifest(Data(contentsOf: root.appendingPathComponent("manifest.json")))
    }

    static func decodeManifest(_ data: Data) throws -> Manifest {
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard manifest.schemaVersion == 2 else { throw JVMFrontendError(message: "Unsupported JVM stdlib source manifest version.") }
        let paths = manifest.declarations.map(\.virtualPath)
        guard paths.count == Set(paths).count else { throw JVMFrontendError(message: "Duplicate JVM stdlib declaration path.") }
        return manifest
    }
    static func read(_ path: String, commonSource: Bool = false) throws -> Data {
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { throw JVMFrontendError(message: "Invalid JVM stdlib resource path.") }
        return try Data(contentsOf: resourceRoot().appendingPathComponent(commonSource ? path : "jvm/" + path))
    }

    private struct CallableReferenceProjection: Sendable {
        let path: String
        let source: Data
        let arities: [String: Int]
    }

    private static let callableReferences: Result<CallableReferenceProjection, Error> = Result {
        let entries = try manifest().declarations.filter { $0.consumerProjection == .callableReferenceArities }
        guard entries.count == 1, let entry = entries.first, entry.commonSource == true, entry.excludeFromStdlibBuild else {
            throw JVMFrontendError(message: "Expected a single common callable reference declaration source.")
        }
        let source = try read(entry.path, commonSource: true)
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let tokens = KotlinLexer(file: FileID(rawValue: 0), source: source, interner: interner, diagnostics: diagnostics).lexAll()
        let (syntax, root) = KotlinParser(tokens: tokens, interner: interner, diagnostics: diagnostics).parseFile()
        let builder = BuildASTPhase()
        let arena = ASTArena()
        var projection = Data()
        var arities: [String: Int] = [:]
        for case let .node(id) in syntax.children(of: root) {
            let node = syntax.node(id)
            switch node.kind {
            case .packageHeader:
                let package = builder.extractQualifiedPath(from: id, in: syntax, interner: interner, isPackageHeader: true)
                guard package.map(interner.resolve) == ["kotlin", "reflect"] else {
                    throw JVMFrontendError(message: "Unexpected callable reference package.")
                }
            case .interfaceDecl:
                let declaration = builder.makeInterfaceDecl(from: id, in: syntax, interner: interner, astArena: arena)
                guard declaration.superTypes.count == 2,
                      case let .named(path, arguments, false) = arena.typeRef(declaration.superTypes[0]),
                      path == [interner.intern("KFunction")], arguments.count == 1,
                      case let .functionType([], nil, parameters, _, false, false) = arena.typeRef(declaration.superTypes[1]),
                      declaration.typeParams.count == parameters.count + 1 else { continue }
                let name = "kotlin/reflect/" + interner.resolve(declaration.name)
                guard arities.updateValue(parameters.count, forKey: name) == nil else {
                    throw JVMFrontendError(message: "Duplicate callable reference declaration: " + name)
                }
            default: continue
            }
            projection.append(source[node.range.start.offset ..< node.range.end.offset])
            projection.append(0x0A)
        }
        guard !diagnostics.hasError, !arities.isEmpty else {
            throw JVMFrontendError(message: "Invalid callable reference declarations.")
        }
        return CallableReferenceProjection(path: entry.path, source: projection, arities: arities)
    }

    static func callableReferenceArity(_ name: String) -> Int? {
        try? callableReferences.get().arities[name]
    }

    static func readDeclaration(_ declaration: Declaration) throws -> Data {
        if declaration.consumerProjection == .callableReferenceArities {
            let projection = try callableReferences.get()
            guard projection.path == declaration.path else { throw JVMFrontendError(message: "Unexpected callable reference source.") }
            return projection.source
        }
        let source = try read(declaration.path, commonSource: declaration.commonSource == true)
        guard declaration.path.hasSuffix(BundledStdlibTemplate.fileSuffix) else { return source }
        let expanded = try BundledStdlibTemplate.expand(source, at: declaration.path, platform: .jvm)
        // Each JVM manifest entry owns one virtual path and one facade.
        guard expanded.count == 1, let expansion = expanded.first else {
            throw JVMFrontendError(message: "JVM declaration template must expand to one source: " + declaration.path)
        }
        return expansion.contents
    }

    static func isSourceFile(_ url: URL) -> Bool {
        url.pathExtension == "kt" || url.lastPathComponent.hasSuffix(BundledStdlibTemplate.fileSuffix)
    }

    static func platformImplementationSources(at directory: URL) throws -> [(path: String, contents: Data)] {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw JVMFrontendError(message: "Missing JVM stdlib implementation directory.")
        }
        let resources = enumerator.compactMap { $0 as? URL }.filter(Self.isSourceFile).sorted { $0.path < $1.path }
        var sources: [(path: String, contents: Data)] = []
        var claimedPaths: Set<String> = []
        func append(path: String, contents: Data) throws {
            guard claimedPaths.insert(path).inserted else {
                throw JVMFrontendError(message: "Duplicate JVM stdlib implementation path: " + path)
            }
            sources.append((path, contents))
        }
        for url in resources {
            let contents = try Data(contentsOf: url)
            if url.pathExtension == "kt" {
                try append(path: url.path, contents: contents)
            } else {
                for output in try BundledStdlibTemplate.expand(contents, at: url.path, platform: .jvm) {
                    try append(path: output.relativePath + ".kt", contents: output.contents)
                }
            }
        }
        guard !sources.isEmpty else { throw JVMFrontendError(message: "Empty JVM stdlib implementation profile.") }
        return sources.sorted { $0.path < $1.path }
    }

    static func runtimePlatformFingerprintParts(at root: URL) throws -> [String] {
        // Enumerated paths use the physical ancestor (including /private/var
        // on macOS). Derive relative keys from that same root.
        let root = CompilerFileSystem.canonicalExistingURL(root) ?? root
        let jvm = root.appendingPathComponent("jvm")
        guard let files = FileManager.default.enumerator(at: jvm, includingPropertiesForKeys: nil) else {
            throw JVMFrontendError(message: "Missing JVM stdlib resources.")
        }
        let sources = files.compactMap { $0 as? URL }.filter(Self.isSourceFile)
        var parts = [FileFingerprint.sha256Hex(try Data(contentsOf: jvm.appendingPathComponent("manifest.json")))]
        let rootDepth = root.pathComponents.count
        for source in sources.sorted(by: { $0.path < $1.path }) {
            parts.append(source.pathComponents.dropFirst(rootDepth).joined(separator: "/"))
            parts.append(FileFingerprint.sha256Hex(try Data(contentsOf: source)))
        }
        return parts
    }

    package static func runtimeSourceFingerprint() throws -> String {
        var parts = try runtimePlatformFingerprintParts(at: resourceRoot())
        let catalog = try manifest()
        let common = Set(catalog.commonSources + catalog.declarations.filter { $0.commonSource == true }.map(\.path))
        for path in common.sorted() {
            parts.append(path)
            parts.append(FileFingerprint.sha256Hex(try read(path, commonSource: true)))
        }
        return ContentAddressedStore.makeKey(parts: parts)
    }

    static func nominalNames(in ctx: CompilationContext) throws -> Set<String> {
        let package = try NSRegularExpression(pattern: #"(?m)^\s*package\s+([A-Za-z_][A-Za-z0-9_.]*)"#)
        let nominal = try NSRegularExpression(pattern: #"(?m)^\s*(?:(?:public|private|internal|protected|open|abstract|sealed|data|enum|annotation|value|fun)\s+)*(?:class|interface|object|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
        var names: Set<String> = []
        for file in ctx.sourceManager.fileIDs()
        where ctx.jvmStdlibDeclarationFiles.contains(file) || ctx.jvmJDKPlatformDeclarationFiles.contains(file)
            || ctx.options.stdlibOnly && ctx.sourceManager.origin(of: file) == .user {
            let source = String(decoding: ctx.sourceManager.contents(of: file), as: UTF8.self) as NSString
            let range = NSRange(location: 0, length: source.length)
            guard let match = package.firstMatch(in: source as String, range: range) else { continue }
            let prefix = source.substring(with: match.range(at: 1)).replacingOccurrences(of: ".", with: "/")
            for match in nominal.matches(in: source as String, range: range) { names.insert(prefix + "/" + source.substring(with: match.range(at: 1))) }
        }
        return names
    }
    static func selectedDeclarations(in ctx: CompilationContext) throws -> [Declaration] {
        let declarations = try manifest().declarations
        let optionalIdentifiers = Set(declarations.flatMap { $0.consumerIdentifiers ?? [] })
        let referencedIdentifiers = ctx.options.stdlibOnly ? [] : sourceReferences(to: optionalIdentifiers, in: ctx)
        let usesKotlinPath = !ctx.options.stdlibOnly
            && declarations.contains { $0.consumerCapability == .kotlinPath }
            && userSourcesUseKotlinPath(in: ctx)
        return declarations.filter { declaration in
            if ctx.options.stdlibOnly && declaration.excludeFromStdlibBuild { return false }
            if !ctx.options.stdlibOnly && declaration.onlyForStdlibBuild == true { return false }
            if !ctx.options.stdlibOnly, !declaration.isAvailableToConsumer(usesKotlinPath: usesKotlinPath) {
                return false
            }
            if let identifiers = declaration.consumerIdentifiers,
               !ctx.options.stdlibOnly, identifiers.isDisjoint(with: referencedIdentifiers) { return false }
            return true
        }
    }

    static func injectDeclarations(into ctx: CompilationContext, selected: [Declaration]? = nil) throws {
        for declaration in try selected ?? selectedDeclarations(in: ctx) {
            if let companion = declaration.companionSingletonField,
               let owner = ctx.jvmImports?.hierarchyClassInfo(companion.owner),
               !owner.fields.contains(where: {
                   $0.name == companion.name && $0.descriptor == "L" + companion.companion + ";"
                       && $0.isPublic && $0.isStatic && !$0.inherited
               }) { continue }
            var source = try readDeclaration(declaration)
            if !ctx.options.stdlibOnly, let extra = declaration.appendForConsumers {
                let content = String(decoding: try read(extra), as: UTF8.self)
                source.append(Data(content.split(separator: "\n", omittingEmptySubsequences: false).dropFirst().joined(separator: "\n").utf8))
            }
            guard !ctx.sourceManager.containsFile(path: declaration.virtualPath) else { throw JVMFrontendError(message: "Duplicate JVM stdlib declaration injection.") }
            let file = ctx.sourceManager.addFile(path: declaration.virtualPath, contents: source, origin: .residualStdlib)
            if declaration.textOperationFallback == true {
                ctx.jvmTextOperationFallbackFiles.insert(file)
            }
            ctx.jvmStdlibDeclarationFiles.insert(file)
            if let owners = declaration.preserveAuthoredMemberSignaturesFor, !owners.isEmpty {
                ctx.jvmCatalogAuthoredMemberSignatureOwners[file] = owners
            }
            for owner in declaration.jdkNominalBindings ?? [] {
                guard ctx.jvmCatalogJDKNominalFiles.updateValue(file, forKey: owner) == nil else {
                    throw JVMFrontendError(message: "Duplicate JVM catalog JDK nominal owner: " + owner)
                }
            }
            if let binding = declaration.textLibraryBinding {
                ctx.jvmTextLibraryBindings[file] = binding
            }
            if declaration.runtimeFacade != nil {
                ctx.externalJVMFacadeFiles.insert(file)
            }
            if declaration.excludeFromStdlibBuild && declaration.runtimeFacade == nil {
                ctx.jvmConsumerEmittedStdlibFiles.insert(file)
            }
        }
    }

    /// Only the actual catalog entry and its declared nominal owner may
    /// retain authored Kotlin types when binding a classfile member.
    static func preservesAuthoredMemberSignature(file: FileID, ownerFQName: [InternedString],
                                                  in ctx: CompilationContext) -> Bool {
        guard ctx.jvmStdlibDeclarationFiles.contains(file),
              let owners = ctx.jvmCatalogAuthoredMemberSignatureOwners[file] else { return false }
        return owners.contains(ownerFQName.map(ctx.interner.resolve))
    }

    private static func userSourcesUseKotlinPath(in ctx: CompilationContext) -> Bool {
        for file in ctx.sourceManager.fileIDs()
        where ctx.sourceManager.origin(of: file) == .user {
            let source = String(decoding: ctx.sourceManager.contents(of: file), as: UTF8.self)
            if JVMJDKClasspath.usesKotlinPath(in: source) { return true }
        }
        return false
    }

    private static func sourceReferences(to identifiers: Set<String>, in ctx: CompilationContext) -> Set<String> {
        guard !identifiers.isEmpty else { return [] }
        var referenced: Set<String> = []
        for file in ctx.sourceManager.fileIDs() where ctx.sourceManager.origin(of: file) == .user {
            let contents = ctx.sourceManager.contents(of: file)
            let text = String(decoding: contents, as: UTF8.self)
            let mightUseRangeOperator = identifiers.contains("rangeTo") && text.contains("..")
            guard mightUseRangeOperator || text.contains("downTo") || identifiers.contains(where: { text.contains($0) }) else { continue }
            let interner = StringInterner()
            let lexer = KotlinLexer(file: file, source: contents, interner: interner, diagnostics: DiagnosticEngine())
            var fileReferences: Set<String> = []
            var hasRangeType = false
            var hasDescendingRange = false
            var hasMembershipOperator = false
            var beginsForHeader = false
            var forHeaderParentheses: [Bool] = []
            var literalRangeTypes: Set<String> = []
            let tokens = lexer.lexAll()
            for (index, token) in tokens.enumerated() {
                switch token.kind {
                case .keyword(.for):
                    beginsForHeader = true
                case .symbol(.lParen):
                    forHeaderParentheses.append(beginsForHeader)
                    beginsForHeader = false
                case .symbol(.rParen):
                    if !forHeaderParentheses.isEmpty { forHeaderParentheses.removeLast() }
                    beginsForHeader = false
                case let .identifier(name), let .backtickedIdentifier(name):
                    let name = interner.resolve(name)
                    if identifiers.contains(name) { fileReferences.insert(name) }
                    if rangeTypeIdentifiers.contains(name) { hasRangeType = true }
                    if name == "downTo" { hasDescendingRange = true }
                    beginsForHeader = false
                case .keyword(.in):
                    if forHeaderParentheses.last != true { hasMembershipOperator = true }
                    beginsForHeader = false
                case .symbol(.dotDot), .symbol(.dotDotLt):
                    if identifiers.contains("rangeTo") { fileReferences.insert("rangeTo") }
                    let operands = [index - 1, index + 1].filter(tokens.indices.contains)
                    for operand in operands {
                        switch tokens[operand].kind {
                        case .intLiteral: literalRangeTypes.insert("IntRange")
                        case .charLiteral: literalRangeTypes.insert("CharRange")
                        case .longLiteral: literalRangeTypes.insert("LongRange")
                        default: break
                        }
                    }
                    beginsForHeader = false
                default:
                    beginsForHeader = false
                    break
                }
            }
            let hasKotlinRangesImport = text.range(
                of: #"(?m)^\s*import\s+kotlin\s*\.\s*ranges\s*\."#,
                options: .regularExpression
            ) != nil
            let usesDescendingRangeFunctions = hasDescendingRange
                && (!fileReferences.isDisjoint(with: rangeFunctionIdentifiers) || hasMembershipOperator)
            if !fileReferences.isDisjoint(with: rangeFunctionIdentifiers) {
                fileReferences.formUnion(literalRangeTypes.intersection(identifiers))
            }
            let hasRangeContext = hasRangeType || hasKotlinRangesImport || usesDescendingRangeFunctions
                || fileReferences.contains("rangeTo")
            if hasRangeContext {
                referenced.formUnion(fileReferences)
                if usesDescendingRangeFunctions && hasMembershipOperator && identifiers.contains("contains") {
                    referenced.insert("contains")
                }
            } else {
                referenced.formUnion(fileReferences.subtracting(rangeFunctionIdentifiers))
            }
            if referenced == identifiers { break }
        }
        return referenced
    }
}
