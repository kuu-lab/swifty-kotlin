import struct CompilerJVMABI.JVMImportedComposeCall
import Foundation

/// Classpath lookup follows the caller's entry order. ZIP decoding is shared
/// with KLIB, including bounded entry reads and CRC validation.
final class JVMClasspathIndex {
    var classes: [String: JVMClassInfo] = [:]
    var sourceClasses: [FileID: JVMClassInfo] = [:]
    var methods: [SymbolID: JVMForeignMethod] = [:]
    private(set) var declarationFiles: Set<FileID> = []
    var kotlinMetadataByClass: [String: JVMKotlinClassMetadata] = [:]
    var metadataChecked: Set<String> = []
    var extensionSymbols: Set<SymbolID> = []
    private weak var boundSymbols: SymbolTable?
    private var methodsByOwnerAndName: [String: [String: [JVMForeignMethod]]] = [:]
    private(set) var classpathStubFiles: Set<FileID> = []
    var importedDefaultMethods: [SymbolID: JVMForeignMethod] = [:]
    var importedValueParameterConstructors: [SymbolID: (bridge: JVMForeignMethod, defaults: JVMForeignMethod?)] = [:]
    var importedConstructorDefaults: [SymbolID: JVMForeignMethod] = [:]
    var importedTopLevelGetters: [SymbolID: JVMForeignMethod] = [:]
    private var kotlinFacadeMethods: [FileID: [JVMForeignMethod]] = [:]
    private var facadeMethodsByRange: [SourceRange: JVMForeignMethod] = [:]
    private var kotlinFacadeGetters: [FileID: [JVMForeignMethod]] = [:]
    let pluginBindings = JVMClasspathPluginBindings()
    var importedComposableParameters: [SymbolID: Set<Int>] { pluginBindings.callbackParameters }
    var importedComposeCalls: [SymbolID: JVMImportedComposeCall] { pluginBindings.importedCalls }
    var importedComposableSymbols: Set<SymbolID> { pluginBindings.composableSymbols }
    private var pluginFileState: [JVMPluginFileStateKey: FileID] = [:]

    func pluginFile(for key: JVMPluginFileStateKey) -> FileID? {
        pluginFileState[key]
    }

    func setPluginFile(_ file: FileID?, for key: JVMPluginFileStateKey) {
        pluginFileState[key] = file
    }
    var composeContentSymbols: Set<SymbolID> { pluginBindings.contentSymbols }

    private(set) var fallbackClassFiles: [(String, Data)] = []
    /// Classes kept indexed for signature mapping and d8 input while
    /// `inject(into:)` emits Kotlin stubs only for the subset reachable from
    /// user sources. Explicitly lazy entries (Android framework jars or
    /// selected JDK module packages) and oversized classpaths use this so
    /// importing every framework/library class cannot exhaust the symbol table.
    private(set) var lazyClassNames: Set<String> = []
    private var requiredLazyClassNames: Set<String> = []
    private var hierarchyClasses: [String: JVMClassInfo] = [:]
    private var sourcePackages: Set<String> = []
    private var sourceClassNames: Set<String> = []

    private static func binaryPackage(_ name: String) -> String {
        name.lastIndex(of: "/").map { String(name.prefix(upTo: $0)) } ?? ""
    }
    private var innerClassMetadata: [String: JVMInnerClassInfo] = [:]
    private var innerClassesByOwner: [String: [JVMInnerClassInfo]] = [:]
    private var overrideSignaturesByOwner: [String: Set<OverrideSignature>] = [:]
    /// Covered names for the `inject(into:)` run in progress; supertypes that
    /// resolve to bundled/synthetic Kotlin declarations rather than stubs.
    private var activeCoveredNames: Set<String> = []
    private(set) var runtimeCapabilities: Set<JVMClasspathRuntimeCapability> = []

    private static let defaultAutomaticLazyClasspathMemberLimit = 20_000

    func method(for symbol: SymbolID) -> JVMForeignMethod? {
        if let method = methods[symbol] { return method }
        _ = boundSymbols?.functionSignature(for: symbol)
        return methods[symbol]
    }

    func setMethod(_ method: JVMForeignMethod, for symbol: SymbolID) {
        methods[symbol] = method
    }

    func isExtension(_ symbol: SymbolID) -> Bool {
        _ = method(for: symbol)
        return extensionSymbols.contains(symbol)
    }

    static func load(
        _ paths: [String], lazilyInjecting lazyPaths: Set<String> = [],
        platformClassFiles: [JVMJDKClasspath.ClassFile] = [],
        fallbackClassFiles: [(String, Data)] = [],
        lazyFallbackClassFiles: [(String, Data)] = [],
        sourcePackages: Set<String> = [], sourceClassNames: Set<String> = [],
        requiredLazyClassNames: Set<String> = [],
        automaticLazyClasspathMemberLimit: Int = defaultAutomaticLazyClasspathMemberLimit,
        archiveJobs: Int = min(4, ProcessInfo.processInfo.activeProcessorCount),
        archiveCache: JVMClasspathArchiveCache? = nil
    ) throws -> JVMClasspathIndex {
        let result = JVMClasspathIndex()
        result.requiredLazyClassNames = requiredLazyClassNames
        result.sourcePackages = sourcePackages
        result.sourceClassNames = sourceClassNames
        try result.acquireRawClasses(
            paths, lazilyInjecting: lazyPaths, platformClassFiles: platformClassFiles,
            fallbackClassFiles: fallbackClassFiles, lazyFallbackClassFiles: lazyFallbackClassFiles,
            archiveJobs: archiveJobs, archiveCache: archiveCache
        )
        result.projectAcquiredClasses(automaticLazyClasspathMemberLimit: automaticLazyClasspathMemberLimit)
        return result
    }

    /// Acquire the selected physical classes in platform, classpath-entry,
    /// fallback order before deriving any source projection or hierarchy cache.
    private func acquireRawClasses(
        _ paths: [String], lazilyInjecting lazyPaths: Set<String>,
        platformClassFiles: [JVMJDKClasspath.ClassFile],
        fallbackClassFiles: [(String, Data)], lazyFallbackClassFiles: [(String, Data)],
        archiveJobs: Int, archiveCache: JVMClasspathArchiveCache?
    ) throws {
        let descriptors = JVMDescriptorCache()
        var seen: Set<String> = []
        func insert(_ info: JVMClassInfo, isLazy: Bool = false) {
            guard seen.insert(info.name).inserted else { return }
            hierarchyClasses[info.name] = info
            if isLazy { lazyClassNames.insert(info.name) }
        }
        if let archiveCache, !platformClassFiles.isEmpty {
            let platformClasses = try archiveCache.loadPlatform(platformClassFiles) {
                try platformClassFiles.map {
                    try Self.readClass(Array($0.contents), path: $0.path, descriptorCache: descriptors)
                }
            }
            platformClasses.forEach { insert($0) }
        } else {
            for classFile in platformClassFiles {
                insert(try Self.readClass(Array(classFile.contents), path: classFile.path, descriptorCache: descriptors))
            }
        }
        lazyClassNames.formUnion(hierarchyClasses.keys)
        for path in paths {
            let isLazy = lazyPaths.contains(URL(fileURLWithPath: path).standardizedFileURL.path)
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else {
                throw JVMFrontendError(message: "JVM classpath entry does not exist: \(path)")
            }
            if directory.boolValue {
                try Self.forEachClassFile(inDirectory: URL(fileURLWithPath: path, isDirectory: true)) { file, relative in
                    insert(try Self.readClass(Array(Data(contentsOf: file)), path: relative, descriptorCache: descriptors), isLazy: isLazy)
                }
            } else {
                let url = URL(fileURLWithPath: path)
                let data = try Data(contentsOf: url)
                if let archiveCache {
                    let classes = try archiveCache.load(path: url.standardizedFileURL.path, data: data) {
                        var decoded: [JVMClassInfo] = []
                        try Self.readArchive(data, descriptorCache: descriptors, archiveJobs: archiveJobs) { decoded.append($0) }
                        return decoded
                    }
                    classes.forEach { insert($0, isLazy: isLazy) }
                } else {
                    try Self.readArchive(data, descriptorCache: descriptors, archiveJobs: archiveJobs) { insert($0, isLazy: isLazy) }
                }
            }
        }
        // Preserve an explicitly supplied resource class, including when its
        // JAR will be dexed along with the application.
        for (files, isLazy) in [(fallbackClassFiles, false), (lazyFallbackClassFiles, true)] {
            for (path, data) in files where !seen.contains(String(path.dropLast(".class".count))) {
                insert(try Self.readClass(Array(data), path: path, descriptorCache: descriptors), isLazy: isLazy)
                self.fallbackClassFiles.append((path, data))
            }
        }
    }

    /// Finalize source projection only once the raw physical winners are known.
    private func projectAcquiredClasses(automaticLazyClasspathMemberLimit: Int) {
        linkKotlinMultifileFacades()
        indexInnerClasses()
        for var info in hierarchyClasses.values where isImportableClassifier(info.name, visited: []) {
            if !sourcePackages.contains(Self.binaryPackage(info.name)) {
                info.methods.removeAll(where: \.isPackagePrivate)
                info.fields.removeAll(where: \.isPackagePrivate)
            }
            classes[info.name] = info
        }
        let runtimeProbes = JVMFrameworkClasspathExposureRules.runtimeProbes.filter { $0.matches(in: classes) }
        runtimeCapabilities = Set(runtimeProbes.map(\.capability))
        let lazyRuntimePrefixes = runtimeProbes.map(\.lazyPackagePrefix)
        lazyClassNames.formUnion(classes.keys.filter { name in
            lazyRuntimePrefixes.contains { name.hasPrefix($0) }
        })
        let eagerClasspathMemberCount = classes.values.reduce(0) { count, info in
            lazyClassNames.contains(info.name) ? count : count + 1 + info.methods.count + info.fields.count
        }
        if eagerClasspathMemberCount >= automaticLazyClasspathMemberLimit {
            // Eager stubs for a classpath this large can exhaust the synthetic
            // symbol band. Keep every class indexed, but emit only the classes
            // reachable from user sources and eager signatures. Fallback
            // classes retain their explicitly assigned eager/lazy policy.
            let fallbackClassNames = Set(fallbackClassFiles.map {
                String($0.0.dropLast(".class".count))
            })
            lazyClassNames.formUnion(Set(hierarchyClasses.keys).subtracting(fallbackClassNames))
        }
        importInheritedMembers(for: Set(classes.keys).subtracting(lazyClassNames))
    }

    private static func readArchive(
        _ data: Data, descriptorCache: JVMDescriptorCache,
        archiveJobs: Int = 1, _ insert: (JVMClassInfo) -> Void
    ) throws {
        let archive = try ZipArchive(data: data)
        let entries = archive.entries.filter { entry in
            entry.name.hasSuffix(".class") && !entry.name.hasPrefix("META-INF/")
                && !entry.name.hasSuffix("module-info.class") && !entry.name.hasSuffix("package-info.class")
        }.sorted { $0.name < $1.name }
        if archiveJobs > 1 && entries.count >= 128 {
            let ranges = archiveBatches(entries)
            let batches = try SemaPerFileExecutor.collect(count: ranges.count, jobs: archiveJobs, cancelOnFirstError: true) { index in
                let batchDescriptors = JVMDescriptorCache()
                return try entries[ranges[index]].map { entry in
                    try readClass(archive.contents(of: entry), path: entry.name, descriptorCache: batchDescriptors)
                }
            }
            for batch in batches {
                for info in batch { insert(info) }
            }
        } else {
            for entry in entries {
                insert(try readClass(archive.contents(of: entry), path: entry.name, descriptorCache: descriptorCache))
            }
        }
    }

    private static func archiveBatches(_ entries: [ZipArchive.Entry]) -> [Range<Int>] {
        let typicalCount = 64
        let approximateBatchCount = (entries.count + typicalCount - 1) / typicalCount
        let targetBytes = max(1, entries.reduce(0) { $0 + $1.uncompressedSize } / approximateBatchCount)
        var ranges: [Range<Int>] = []
        var start = 0
        var bytes = 0
        for (index, entry) in entries.enumerated() {
            if index > start && (bytes + entry.uncompressedSize > targetBytes || index - start >= 2 * typicalCount) {
                ranges.append(start ..< index)
                start = index
                bytes = 0
            }
            bytes += entry.uncompressedSize
        }
        ranges.append(start ..< entries.count)
        return ranges
    }

    private static func readClass(
        _ bytes: [UInt8], path: String, descriptorCache: JVMDescriptorCache
    ) throws -> JVMClassInfo {
        var reader = JVMClassReader(bytes: bytes, descriptorCache: descriptorCache)
        let info: JVMClassInfo
        do {
            info = try reader.read()
        } catch {
            throw JVMFrontendError(message: "Cannot read JVM class \(path) at offset \(reader.offset)/\(bytes.count): \(error)")
        }
        guard info.name + ".class" == path else {
            throw JVMFrontendError(message: "JVM class name does not match entry path: \(info.name) in \(path)")
        }
        return info
    }

    static func forEachClassFile(inDirectory directory: URL, _ body: (URL, String) throws -> Void) throws {
        let base = directory.resolvingSymlinksInPath()
        guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isRegularFileKey]) else {
            throw JVMClassfileFormatError()
        }
        let files = enumerator.compactMap { entry -> (file: URL, path: String)? in
            guard let file = entry as? URL, file.pathExtension == "class" else { return nil }
            return (file, file.path)
        }.sorted { $0.path < $1.path }
        let baseDepth = base.pathComponents.count
        for (file, _) in files {
            let relative = file.resolvingSymlinksInPath().pathComponents.dropFirst(baseDepth).joined(separator: "/")
            guard !relative.hasPrefix("META-INF/"), !relative.hasSuffix("module-info.class"),
                  !relative.hasSuffix("package-info.class") else { continue }
            try body(file, relative)
        }
    }

    private func linkKotlinMultifileFacades() {
        for (name, var facade) in hierarchyClasses where !facade.kotlinMultifileParts.isEmpty {
            let multifilePartNames = Set(facade.kotlinMultifileParts)
            var partMethods: [String: JVMForeignMethod] = [:]
            for partName in facade.kotlinMultifileParts {
                guard let part = hierarchyClasses[partName], part.isKotlinMultifilePart else { continue }
                for method in part.methods where method.isStatic && (method.kotlinFunction != nil || method.kotlinSuspendFunction != nil) {
                    let signature = method.name + method.descriptor
                    partMethods[signature] = method
                }
                facade.kotlinTopLevelConstants.merge(part.kotlinTopLevelConstants) { existing, _ in existing }
                for (source, method) in part.kotlinTopLevelProperties {
                    if let getter = facade.methods.first(where: {
                        $0.isStatic && $0.name == method.name && $0.descriptor == method.descriptor
                    }) {
                        facade.kotlinTopLevelProperties.append((source, getter))
                    }
                }
            }
            for index in facade.methods.indices where facade.methods[index].isStatic {
                let method = facade.methods[index]
                guard let part = partMethods[method.name + method.descriptor] else { continue }
                facade.methods[index].kotlinFunction = part.kotlinFunction
                facade.methods[index].kotlinSuspendFunction = part.kotlinSuspendFunction
            }

            var facadeSignatures = Set(facade.methods.filter(\.isStatic).map { $0.name + $0.descriptor })
            var inheritedMethods: [JVMForeignMethod] = []
            var visitedSuperclasses: Set<String> = [facade.name]
            var nextSuperclass = facade.superclass
            while let superclassName = nextSuperclass,
                  visitedSuperclasses.insert(superclassName).inserted,
                  let superclass = hierarchyClasses[superclassName] {
                if multifilePartNames.contains(superclassName), superclass.isKotlinMultifilePart {
                    for method in superclass.methods where method.isStatic
                        && (method.kotlinFunction != nil || method.kotlinSuspendFunction != nil) {
                        let signature = method.name + method.descriptor
                        if facadeSignatures.insert(signature).inserted {
                            inheritedMethods.append(method)
                        }
                    }
                }
                nextSuperclass = superclass.superclass
            }

            var defaultArgumentSignatures = Set(facade.defaultArgumentMethods.map { $0.name + $0.descriptor })
            for method in inheritedMethods {
                facade.methods.append(method.withOwner(facade.name))
                guard let part = hierarchyClasses[method.owner],
                      let defaultMethod = defaultArgumentMethod(for: method, in: part) else { continue }
                let defaultSignature = defaultMethod.name + defaultMethod.descriptor
                if defaultArgumentSignatures.insert(defaultSignature).inserted {
                    facade.defaultArgumentMethods.append(defaultMethod.withOwner(facade.name))
                }
            }
            hierarchyClasses[name] = facade
        }
    }


    private func indexInnerClasses() {
        var ownersWithAuthoritativeMetadata: Set<String> = []
        for info in hierarchyClasses.values where info.hasInnerClassesAttribute {
            ownersWithAuthoritativeMetadata.insert(info.name)
            for entry in info.innerClasses where entry.outerName == info.name {
                innerClassMetadata[entry.name] = entry
            }
        }
        for info in hierarchyClasses.values {
            guard let selfEntry = info.innerClasses.first(where: { $0.name == info.name }),
                  let outer = selfEntry.outerName,
                  !ownersWithAuthoritativeMetadata.contains(outer),
                  innerClassMetadata[selfEntry.name] == nil else { continue }
            innerClassMetadata[selfEntry.name] = selfEntry
        }
        for entry in innerClassMetadata.values {
            if let owner = entry.outerName {
                innerClassesByOwner[owner, default: []].append(entry)
            }
        }
    }

    private func isImportableClassifier(_ name: String, visited: Set<String>) -> Bool {
        guard !visited.contains(name), let info = hierarchyClasses[name],
              info.flags & 0x1000 == 0, !info.hasEnclosingMethod, !info.isKotlinMultifilePart,
              !JVMFrameworkClasspathExposureRules.excludesClasspathClass(info) else { return false }
        if let entry = innerClassMetadata[name] {
            guard let outer = entry.outerName, let shortName = entry.innerName,
                  [UInt16(1), UInt16(4)].contains(entry.access & 0x0007), entry.access & 0x1000 == 0,
                  JVMPortableIdentifier.accepts(shortName), name.hasPrefix(outer + "$"),
                  isImportableClassifier(outer, visited: visited.union([name])) else { return false }
            return true
        }
        guard info.flags & 1 != 0 || sourcePackages.contains(Self.binaryPackage(name)),
              !name.contains("$"),
              name.split(separator: "/").allSatisfy({ JVMPortableIdentifier.accepts(String($0)) }) else { return false }
        return true
    }

    private func kotlinCompanion(of owner: JVMClassInfo) -> JVMClassInfo? {
        let name = owner.name + "$Companion"
        guard owner.isKotlinFileFacade == false, let companion = classes[name],
              companion.isKotlinFileFacade == false,
              owner.fields.contains(where: {
                  $0.name == "Companion" && $0.isStatic && $0.isPublic && $0.descriptor == "L\(name);"
              }) else { return nil }
        return companion
    }

    // Top-level and nested projections keep their distinct Comparable
    // eligibility; companion projections use narrower rules and stay separate.
    private func nominalSupertypeClause(_ info: JVMClassInfo, permitsMetadataComparable: Bool) -> String {
        var parents: [String] = []
        if !info.isInterface, let base = info.superclass,
           (classes[base] != nil || coveredSourceSupertype(base) || sourceClassNames.contains(base) || mappedJavaException(base) != nil),
           let mapped = superclassReference(base, child: info) {
            parents.append(mapped)
        }
        parents += info.interfaces.filter {
            classes[$0] != nil || coveredSourceSupertype($0) || sourceClassNames.contains($0)
                || mappedCollectionMetadataSupertype($0, child: info) != nil
                || permitsMetadataComparable && $0 == "java/lang/Comparable" && info.kotlinComparableSupertype != nil
                || $0 == "java/util/List"
        }.compactMap { supertypeReference($0, child: info) }
        parents = uniqueSupertypes(parents)
        var source = parents.isEmpty ? "" : " : " + parents.joined(separator: ", ")
        let bounds = classTypeParameterBounds(info).bounds
        if !bounds.isEmpty { source += " where " + bounds.joined(separator: ", ") }
        return source
    }

    private func nestedClassDeclarations(of owner: String, indentation: String = "    ") -> String {
        let children = (innerClassesByOwner[owner] ?? [])
            .filter { classes[$0.name] != nil }
            .sorted { ($0.innerName ?? "") < ($1.innerName ?? "") }
        var source = ""
        for entry in children {
            guard let name = entry.innerName, let info = classes[entry.name] else { continue }
            // Classfile companions that Kotlin metadata does not declare are
            // emitted by the synthetic companion block; metadata companions
            // must be emitted here so their supertypes and nested classes
            // stay visible.
            if let ownerInfo = classes[owner],
               kotlinCompanion(of: ownerInfo)?.name == entry.name,
               kotlinMetadata(ownerInfo)?.companion == nil { continue }
            let typeParameters = typeParameterDeclaration(info)
            let visibility = entry.access & 0x0007 == 0x0004 ? "protected " : ""
            if kotlinMetadata(info)?.isCompanion == true {
                source += indentation + visibility + "companion object"
                if name != "Companion" { source += " `\(name)`" }
                var parents: [String] = []
                if let base = info.superclass, base != "java/lang/Object",
                   (classes[base] != nil || coveredSourceSupertype(base)),
                   let superclass = superclassReference(base, child: info) {
                    parents.append(superclass)
                }
                parents += info.interfaces.filter { classes[$0] != nil || coveredSourceSupertype($0) }.compactMap {
                    supertypeReference($0, child: info)
                }
                parents = uniqueSupertypes(parents)
                if !parents.isEmpty { source += " : " + parents.joined(separator: ", ") }
                source += " {\n"
                if let outer = classes[owner] {
                    source += staticFieldDeclarations(
                        outer, excluding: Set(info.kotlinMemberProperties.keys).union(info.kotlinHiddenProperties)
                    )
                }
                source += memberDeclarations(info: info, members: info.methods, allowsCompanion: false)
                source += nestedClassDeclarations(of: entry.name, indentation: indentation + "    ")
                source += indentation + "}\n"
                continue
            }
            if info.flags & 0x2000 != 0 {
                source += annotationClassDeclaration(info, short: name, visibility: visibility, indentation: indentation)
                continue
            }
            if info.flags & 0x4000 != 0 {
                source += enumDeclaration(info, name: name, visibility: visibility, indentation: indentation)
                continue
            }
            // A nested singleton remains a value even if some of its sealed
            // parent's subclasses are outside the parent stub.
            let isSealedObject = info.isKotlinObject
                && classes[owner].map { sealedSubclasses(of: $0).contains(info.name) } == true
                && !info.methods.contains { $0.isStatic && isExposed($0) }
            if isSealedObject {
                source += indentation + visibility + "object `\(name)`"
            } else if info.isInterface {
                source += indentation + visibility + interfaceKeyword(info) + " `\(name)`" + typeParameters
            } else {
                let classKind = classKeyword(info)
                let isInner = entry.access & 0x0008 == 0
                let constructor = info.methods.contains {
                    $0.isConstructor && $0.parameters.isEmpty && !$0.isProtected
                } ? "()" : " private constructor()"
                source += indentation + visibility + (isInner ? "inner " : "") + classKind + "`\(name)`\(typeParameters)" + constructor
            }
            source += nominalSupertypeClause(info, permitsMetadataComparable: false)
            source += " {\n"
            // Kotlin forbids companion objects inside inner (non-static
            // member) classes; their statics are unreachable anyway.
            source += memberDeclarations(info: info, members: info.methods,
                                         allowsCompanion: !isSealedObject && entry.access & 0x0008 != 0,
                                         projectsKotlinObject: isSealedObject)
            source += nestedClassDeclarations(of: entry.name, indentation: indentation + "    ")
            source += indentation + "}\n"
        }
        return source
    }

    private func genericFieldAccessor(_ field: JVMForeignField, in info: JVMClassInfo, type: JVMValueType) -> JVMForeignMethod {
        var accessor = JVMForeignMethod(owner: info.name, name: field.name, descriptor: "()" + field.descriptor,
            parameters: [], result: type, isStatic: field.isStatic, isInterface: info.isInterface, isAbstract: false)
        accessor.genericSignature = field.genericSignature.map { "()" + $0 }
        return accessor
    }

    private func staticFieldDeclarations(_ info: JVMClassInfo, excluding: Set<String> = []) -> String {
        info.fields.compactMap { field -> String? in
            guard !excluding.contains(field.name),
                  field.isPublic, field.isStatic, field.access & 0x4000 == 0,
                  field.constantValue == nil, JVMPortableIdentifier.accepts(field.name),
                  let type = try? JVMDescriptor.parse("()" + field.descriptor).1,
                  field.descriptor != "L\(info.name)$\(field.name);",
                  expose(type) || field.isFinal && type.referenceName.map(Self.jdkToKotlinTypeNames.keys.contains) == true
            else { return nil }
            let accessor = genericFieldAccessor(field, in: info, type: type)
            let sourceType = javaGenericTypes(accessor, forceJavaSignature: true)?.result ?? kotlinType(type)
            let setter = field.isFinal ? "" : " set(value) {}"
            return (field.isFinal ? "val " : "var ") + "`\(field.name)`: " + sourceType + " get() = null!!\(setter)\n"
        }.joined()
    }

    private func sealedSubclasses(of info: JVMClassInfo) -> [String] {
        // Sealed subclasses may live outside the owner's inline nest, but a
        // missing direct subclass must still keep the class non-sealed so
        // reachability diagnostics can fire. The lazy-reference closure pulls
        // every present sealed subclass into the module.
        let children = info.kotlinSealedSubclasses
        return children.allSatisfy { classes[$0] != nil } ? children : []
    }

    private func classKeyword(_ info: JVMClassInfo) -> String {
        if !sealedSubclasses(of: info).isEmpty { return "sealed class " }
        if info.flags & 0x0400 != 0 { return "abstract class " }
        return info.flags & 0x0010 != 0 ? "class " : "open class "
    }

    private func interfaceKeyword(_ info: JVMClassInfo) -> String {
        if !sealedSubclasses(of: info).isEmpty { return "sealed interface" }
        if !info.kotlinReadOnlyCollectionSupertypes.isEmpty { return "interface" }
        return isSAM(info.name) ? "fun interface" : "interface"
    }
    private static let requiresOptInDescriptor = "L" + KnownCompilerAnnotation.requiresOptIn.rawValue.replacingOccurrences(of: ".", with: "/") + ";"

    /// Only an annotation class carrying the ordinary RequiresOptIn metadata
    /// has opt-in authority. Other enum field annotations keep their existing
    /// classpath exposure policy.
    private func enumEntryOptInAnnotations(_ field: JVMForeignField) -> [JVMAnnotation] {
        field.annotations.filter { annotation in
            guard annotation.descriptor.hasPrefix("L"), annotation.descriptor.hasSuffix(";"),
                  let marker = classes[String(annotation.descriptor.dropFirst().dropLast())],
                  marker.isAnnotation else { return false }
            return marker.annotations.contains { $0.descriptor == Self.requiresOptInDescriptor }
        }
    }

    private func enumDeclaration(_ info: JVMClassInfo, name: String, visibility: String = "", indentation: String = "") -> String {
        let entries = info.fields.filter {
            $0.isEnumEntry && $0.descriptor == "L\(info.name);" && JVMPortableIdentifier.accepts($0.name)
        }.map { field in
            let markers = enumEntryOptInAnnotations(field).compactMap { annotationInstanceSource($0, depth: 0) }
            return markers.map { "@" + $0 + " " }.joined() + "`\(field.name)`"
        }
        let autoGeneratedMethods = [
            "values()[L\(info.name);",
            "valueOf(Ljava/lang/String;)L\(info.name);",
            "getEntries()Lkotlin/enums/EnumEntries;",
            // Inherited java.lang.Enum.valueOf(Class, String) is not the
            // Kotlin enum factory; exposing it would suppress the synthetic
            // companion valueOf(name) on companion-less enums.
            "valueOf(Ljava/lang/Class;Ljava/lang/String;)Ljava/lang/Enum;",
        ]
        let members = info.methods.filter {
            !$0.isConstructor && (!($0.isStatic && autoGeneratedMethods.contains($0.name + $0.descriptor)))
        }
        let parents = uniqueSupertypes(info.interfaces.filter { classes[$0] != nil }.compactMap { supertypeReference($0, child: info) })
        var source = indentation + visibility + "enum class `\(name)`"
        if !parents.isEmpty { source += " : " + parents.joined(separator: ", ") }
        source += " {\n"
        source += indentation + "    " + entries.joined(separator: ", ") + ";\n"
        source += memberDeclarations(info: info, members: members)
        source += nestedClassDeclarations(of: info.name, indentation: indentation + "    ")
        return source + indentation + "}\n"
    }

    private func importInheritedMembers(for classNames: Set<String>) {
        func key(_ method: JVMForeignMethod) -> String {
            method.name + method.descriptor.prefix(through: method.descriptor.firstIndex(of: ")")!)
        }
        func accessibleMethod(_ method: JVMForeignMethod, on info: JVMClassInfo) -> JVMForeignMethod {
            var result = JVMForeignMethod(owner: info.name, name: method.name, descriptor: method.descriptor, parameters: method.parameters,
                                          result: method.result, isStatic: method.isStatic, isInterface: info.isInterface, isAbstract: method.isAbstract)
            result.isFinal = method.isFinal; result.isSpecial = method.isSpecial; result.isSuspend = method.isSuspend
            result.isProtected = method.isProtected
            result.isSynthetic = method.isSynthetic
            result.annotations = method.annotations
            result.annotationDefault = method.annotationDefault
            result.kotlinSuspendFunction = method.kotlinSuspendFunction
            result.isVarargs = method.isVarargs
            result.genericResultParameter = method.genericResultParameter
            // genericSignature stays nil here: the signature's type variables
            // belong to the hidden declaring class, not to `info` whose owner
            // this copy now carries.
            result.kotlinCollisionSourceName = method.kotlinCollisionSourceName
            result.kotlinFunction = method.kotlinFunction
            return result
        }
        func interfaceInherits(_ subtype: String, _ supertype: String, visited: Set<String> = []) -> Bool {
            if subtype == supertype { return true }
            guard !visited.contains(subtype), let info = hierarchyClasses[subtype] else { return false }
            return info.interfaces.contains { interfaceInherits($0, supertype, visited: visited.union([subtype])) }
        }
        for name in classNames.sorted() {
            guard let info = classes[name] else { continue }
            var methods = info.methods
            var methodKeys = Set(methods.lazy.map(key))
            var inheritedConstants: [String: JVMForeignField] = [:]
            var interfaceConstantNames: Set<String> = []
            var ambiguousConstants: Set<String> = []
            var visitedConstantOwners: Set<String> = []
            let declaredFieldNames = Set(info.fields.map(\.name))
            func inheritInterfaceConstants(_ name: String) {
                guard visitedConstantOwners.insert(name).inserted, let owner = hierarchyClasses[name],
                      owner.isInterface, owner.isKotlinFileFacade == nil else { return }
                for field in owner.fields where field.isPublic && field.isStatic && field.isFinal
                    && field.constantValue != nil && !declaredFieldNames.contains(field.name) {
                    if !interfaceConstantNames.insert(field.name).inserted {
                        ambiguousConstants.insert(field.name)
                    }
                    inheritedConstants[field.name] = field
                }
                for parent in owner.interfaces { inheritInterfaceConstants(parent) }
            }
            if info.isKotlinFileFacade == nil {
                for parent in info.interfaces { inheritInterfaceConstants(parent) }
            }
            var bridges = info.bridgeMethods
            var interfaces: [String] = []
            var inheritedInterfaces = info.interfaces
            var interfaceVisited: Set<String> = []
            var interfaceMethods: [String: JVMForeignMethod] = [:]
            func inheritInterface(_ name: String) {
                guard interfaceVisited.insert(name).inserted else { return }
                if classes[name] != nil || sourceClassNames.contains(name) || mappedCollectionMetadataSupertype(name, child: info) != nil
                    || name == "java/util/List"
                    || name == "java/lang/Comparable" && info.kotlinComparableSupertype != nil {
                    interfaces.append(name)
                    return
                }
                // Kotlin parents provided by the frontend's bundled sources are
                // never on the classpath; keep the edge so stubs can re-attach
                // the Kotlin hierarchy (emit gates still drop uncovered ones).
                if name.hasPrefix("kotlin/") {
                    interfaces.append(name)
                    inheritInterfaceConstants(name)
                    return
                }
                guard let base = hierarchyClasses[name] else { return }
                bridges += base.bridgeMethods
                for method in base.methods where !method.isStatic && !method.isConstructor && !method.isPackagePrivate {
                    let signature = key(method)
                    if !methodKeys.contains(signature),
                       interfaceMethods[signature].map({ interfaceInherits(method.owner, $0.owner) }) ?? true {
                        // The most specific interface wins independently of the
                        // order of redundant interfaces in the classfile.
                        interfaceMethods[signature] = method
                    }
                }
                for parent in base.interfaces { inheritInterface(parent) }
            }
            var visited: Set<String> = [info.name]
            var next = info.superclass
            var superclass: String?
            var hiddenSegment = true
            while let name = next, visited.insert(name).inserted {
                if superclass == nil, mappedJavaException(name) != nil {
                    superclass = name
                    hiddenSegment = false
                }
                guard let base = hierarchyClasses[name] else {
                    // Same bundled-source Kotlin parent case as inheritInterface.
                    if superclass == nil, sourceClassNames.contains(name) || name.hasPrefix("kotlin/") { superclass = name }
                    break
                }
                let visible = classes[name] != nil
                if (visible || sourceClassNames.contains(name)) && superclass == nil {
                    superclass = name
                    hiddenSegment = false
                }
                for method in base.methods where !method.isConstructor && (method.isStatic || hiddenSegment)
                    && (visible || !method.isProtected)
                    && (!method.isPackagePrivate || Self.binaryPackage(method.owner) == Self.binaryPackage(info.name)
                        && sourcePackages.contains(Self.binaryPackage(method.owner))) {
                    if methodKeys.insert(key(method)).inserted {
                        // A method reference must name an accessible class even
                        // when its implementation is inherited from a hidden base.
                        methods.append(visible ? method : accessibleMethod(method, on: info))
                    }
                }
                if info.isKotlinFileFacade == nil, base.isKotlinFileFacade == nil {
                    for field in base.fields where field.isPublic && field.isStatic && field.isFinal
                        && field.constantValue != nil && !declaredFieldNames.contains(field.name) {
                        if interfaceConstantNames.contains(field.name) { ambiguousConstants.insert(field.name) }
                        if inheritedConstants[field.name] == nil { inheritedConstants[field.name] = field }
                    }
                }
                if hiddenSegment {
                    bridges += base.bridgeMethods
                    inheritedInterfaces += base.interfaces
                }
                next = base.superclass
            }
            for name in inheritedInterfaces { inheritInterface(name) }
            methods += interfaceMethods.keys.sorted().map { accessibleMethod(interfaceMethods[$0]!, on: info) }
            methodKeys.formUnion(interfaceMethods.keys)
            if !bridges.isEmpty {
                var abstractMethods: Set<String> = []
                var abstractVisited: Set<String> = []
                func collectAbstract(_ name: String) {
                    guard abstractVisited.insert(name).inserted, let base = hierarchyClasses[name] else { return }
                    for method in base.methods where method.isAbstract { abstractMethods.insert(key(method)) }
                    for parent in base.interfaces { collectAbstract(parent) }
                    if let parent = base.superclass { collectAbstract(parent) }
                }
                for name in interfaces { collectAbstract(name) }
                if let superclass { collectAbstract(superclass) }
                // Erased imports need a real bridge when an inherited raw method
                // has different parameters from the specialized implementation.
                for bridge in bridges {
                    if info.kotlinComparableSupertype != nil, bridge.name == "compareTo",
                       bridge.descriptor == "(Ljava/lang/Object;)I" { continue }
                    let signature = key(bridge)
                    if abstractMethods.contains(signature), methodKeys.insert(signature).inserted {
                        methods.append(accessibleMethod(bridge, on: info))
                    }
                }
            }
            let fields = info.fields + inheritedConstants.keys.sorted().compactMap { name in
                ambiguousConstants.contains(name) ? nil : inheritedConstants[name]
            }
            var imported = JVMClassInfo(name: info.name, flags: info.flags, superclass: superclass, interfaces: interfaces, methods: methods, fields: fields)
            imported.bridgeMethods = bridges
            imported.defaultArgumentMethods = info.defaultArgumentMethods
            imported.classTypeParameterNames = info.classTypeParameterNames
            imported.kotlinTypeParameterVariance = info.kotlinTypeParameterVariance
            imported.genericSignature = info.genericSignature
            imported.genericSupertypeSignatures = info.genericSupertypeSignatures
            imported.javaClassTypeParameterBounds = info.javaClassTypeParameterBounds
            imported.innerClasses = info.innerClasses
            imported.hasInnerClassesAttribute = info.hasInnerClassesAttribute
            imported.hasEnclosingMethod = info.hasEnclosingMethod
            imported.isKotlinFileFacade = info.isKotlinFileFacade
            imported.kotlinSealedSubclasses = info.kotlinSealedSubclasses
            imported.isKotlinObject = info.isKotlinObject
            imported.kotlinReadOnlyCollectionSupertypes = info.kotlinReadOnlyCollectionSupertypes
            imported.kotlinParameterizedSupertypes = info.kotlinParameterizedSupertypes
            imported.kotlinSupertypes = info.kotlinSupertypes
            imported.kotlinComparableSupertype = info.kotlinComparableSupertype
            imported.kotlinLoweredConstructors = info.kotlinLoweredConstructors
            imported.kotlinValueClassConstructors = info.kotlinValueClassConstructors
            imported.annotations = info.annotations
            imported.hasKotlinMetadata = info.hasKotlinMetadata
            imported.kotlinAnnotationVarargElementNames = info.kotlinAnnotationVarargElementNames
            imported.kotlinStaticProperties = info.kotlinStaticProperties
            imported.kotlinMemberProperties = info.kotlinMemberProperties
            imported.kotlinHiddenProperties = info.kotlinHiddenProperties
            imported.kotlinFieldProperties = info.kotlinFieldProperties
            imported.kotlinTopLevelConstants = info.kotlinTopLevelConstants
            imported.kotlinTopLevelProperties = info.kotlinTopLevelProperties
            classes[info.name] = imported
        }
    }
    func expose(_ type: JVMValueType) -> Bool {
        guard let name = type.referenceName else { return true }
        // Erased function interfaces require Kotlin function-type metadata;
        // their raw Java signatures are not importable declarations.
        if name.hasPrefix("kotlin/jvm/functions/Function") { return false }
        if let element = arrayElementType(name) { return expose(element) }
        return name == "java/lang/String" || name == "java/lang/Object" || name == "java/lang/Class"
            || name == "java/io/InputStream"
            || name == "kotlin/coroutines/Continuation" || classes[name] != nil || sourceClassNames.contains(name)
    }

    func exposeSuspendType(_ type: JVMValueType) -> Bool {
        guard let name = type.referenceName else { return true }
        if name.hasPrefix("kotlin/jvm/functions/Function") { return false }
        if let element = arrayElementType(name) {
            return exposeSuspendType(element)
        }
        return expose(type) || activeCoveredNames.contains(name) || Self.jdkToKotlinTypeNames[name] != nil
            || name == "kotlin/Unit" || name == "kotlin/Nothing"
    }

    func exposesKotlinMetadataClass(_ name: String) -> Bool {
        isCovered(name, covered: activeCoveredNames) || classes[name] != nil
    }

    private func memberSourceName(for method: JVMForeignMethod) -> String {
        kotlinFunction(method)?.name ?? method.sourceName
    }
    private func isLoweredValueClassMember(_ method: JVMForeignMethod) -> Bool {
        method.kotlinFunction?.valueOperatorParameterDescriptors != nil
            || method.kotlinFunction?.valueMemberParameterDescriptors != nil
    }

    private func isExposed(_ method: JVMForeignMethod) -> Bool {
        if isExcludedByFrameworkClasspathRules(method) { return false }
        let exposedName = memberSourceName(for: method)
        guard method.isConstructor || JVMPortableIdentifier.accepts(exposedName) else { return false }
        if isReplacedByComposeContract(method) { return false }
        if method.isConstructor, method.kotlinConstructorParameterSourceTypes != nil {
            return method.parameters.allSatisfy(exposeSuspendType)
        }
        if method.isSynthetic, method.isHiddenByDeprecation { return false }
        if method.isSynthetic, method.kotlinFunction == nil, method.kotlinSuspendFunction == nil,
           kotlinFunction(method) == nil { return false }
        if method.kotlinFunction == nil, method.kotlinSuspendFunction == nil,
           method.parameters.contains(where: { $0.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true })
            || method.result.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true,
           declaringClass(for: method) != nil,
           let function = kotlinFunction(method) {
            let receiverHasFunctionType = function.receiver?.isRootFunctionType == true
            let parametersHaveFunctionType = function.parameters.contains {
                ($0.varargType ?? $0.type).isRootFunctionType
            }
            if receiverHasFunctionType || parametersHaveFunctionType || function.result.isRootFunctionType {
                return true
            }
        }
        if let function = method.kotlinFunction {
            if isLoweredValueClassMember(method) {
                return method.parameters.allSatisfy(exposeSuspendType) && exposeSuspendType(method.result)
            }
            if function.isSuspend {
                guard let suspend = method.kotlinSuspendFunction else { return false }
                let composable = function.composableParameters
                guard composable.isEmpty || hasComposableLambdaFactory else { return false }
                return method.sourceParameters.enumerated().allSatisfy { index, type in
                    let parameterIndex = index - function.leadingParameterCount
                    if composable.contains(parameterIndex)
                        || function.parameters.indices.contains(parameterIndex)
                            && function.parameters[parameterIndex].callbackShape != nil {
                        return type.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true
                    }
                    return exposeSuspendType(type)
                } && exposeSuspendType(suspend.result)
            }
            if method.kotlinComposeABI != nil { return hasComposeRuntime }
            guard function.parameters.count + function.leadingParameterCount
                + (function.isSuspend ? 1 : 0) == method.parameters.count
            else { return false }
            if function.containsFunctionTypes { return true }
            return method.parameters.allSatisfy(exposeSuspendType) && exposeSuspendType(method.result)
        }
        if let suspend = method.kotlinSuspendFunction {
            return JVMPortableIdentifier.accepts(suspend.name)
                && method.sourceParameters.allSatisfy(exposeSuspendType) && exposeSuspendType(suspend.result)
        }
        if method.parameters.allSatisfy(expose), expose(method.result) { return true }
        return javaGenericTypes(method) != nil
    }
    func hasClassFile(_ name: String) -> Bool { hierarchyClasses[name] != nil }

    /// The source projection and classfile must both own the direct
    /// inheritance edge and the parent's ordinary suspend declaration.
    /// Synthetic bootstrap can then defer to the normal inherited scope.
    func projectedDirectInterfaceSuspendMemberOwners(owner: String, name: String, arity: Int) -> [String] {
        func projectedInterface(_ name: String) -> JVMClassInfo? {
            sourceClasses.first { file, info in
                declarationFiles.contains(file) && info.name == name && info.isInterface
            }?.value
        }
        guard let child = projectedInterface(owner),
              let rawChild = hierarchyClasses[owner], rawChild.isInterface else { return [] }
        return child.interfaces.filter { parent in
            guard rawChild.interfaces.contains(parent), projectedInterface(parent) != nil,
                  supertypeReference(parent, child: child) != nil,
                  let rawParent = hierarchyClasses[parent], rawParent.isInterface else { return false }
            let ordinary = rawParent.methods.filter { method in
                guard method.owner == parent, !method.isStatic, !method.isSynthetic,
                      !method.isHiddenByDeprecation, !method.isPackagePrivate, !method.isProtected,
                      let suspend = method.kotlinSuspendFunction, suspend.receiverIsNullable == nil,
                      method.kotlinFunction?.contextParameters.isEmpty != false,
                      suspend.name == name, suspend.parameters.count == arity,
                      method.parameters.count == arity + 1,
                      method.parameters.last?.referenceName == "kotlin/coroutines/Continuation",
                      method.result.referenceName == "java/lang/Object"
                else { return false }
                return isExposed(method)
            }
            return ordinary.count == 1
        }
    }

    func hierarchyClassInfo(_ name: String) -> JVMClassInfo? { hierarchyClasses[name] }

    /// Query the indexed hierarchy without materializing transient stubs.
    func hierarchyClassInfos(matching predicate: (JVMClassInfo) -> Bool) -> [JVMClassInfo] {
        hierarchyClasses.values.filter(predicate)
    }

    func hierarchyOuterName(_ name: String) -> String? {
        innerClassMetadata[name]?.outerName
    }

    /// Java `ConcurrentMap` is Kotlin's mutable-map surface; its JDK classes
    /// still come from classfiles, but their stubs must satisfy `MutableMap`.
    private enum JavaHierarchyTarget: Equatable { case concurrentMap, collectionOrMap, exact(String) }

    private static func reachesJavaHierarchy(_ name: String, in classes: [String: JVMClassInfo], target: JavaHierarchyTarget) -> Bool {
        var visited: Set<String> = []
        var pending = [name]
        while let current = pending.popLast() {
            // Exact targets and Collection/Map names count even without loaded class info.
            if case let .exact(name) = target, current == name { return true }
            if target == .collectionOrMap, current == "java/util/Collection" || current == "java/util/Map" { return true }
            guard visited.insert(current).inserted, let info = classes[current] else { continue }
            // ConcurrentMap requires loaded info or a declared interface edge.
            if target == .concurrentMap, current == "java/util/concurrent/ConcurrentMap"
                || info.interfaces.contains("java/util/concurrent/ConcurrentMap") { return true }
            if let superclass = info.superclass { pending.append(superclass) }
            pending.append(contentsOf: info.interfaces)
        }
        return false
    }

    func isJavaConcurrentMapClass(_ name: String) -> Bool {
        Self.reachesJavaHierarchy(name, in: classes, target: .concurrentMap)
    }

    func inheritsJavaType(_ name: String, _ target: String) -> Bool {
        Self.reachesJavaHierarchy(name, in: classes, target: .exact(target))
    }

    static func javaGetterPropertyName(_ method: String) -> String? {
        guard method.hasPrefix("get"), method.count > 3 else { return nil }
        let suffix = method.dropFirst(3)
        guard suffix.first?.isUppercase == true else {
            return String(suffix)
        }
        let initialUppercase = suffix.prefix(while: \.isUppercase)
        let count = initialUppercase.count
        let lowercasedCount = count > 1 && count < suffix.count ? count - 1 : count
        return suffix.prefix(lowercasedCount).lowercased() + suffix.dropFirst(lowercasedCount)
    }

    func kotlinType(_ type: JVMValueType) -> String {
        switch type {
        case .byte: return "kotlin.Byte"
        case .short: return "kotlin.Short"
        case .char: return "kotlin.Char"
        case .uint: return "kotlin.UInt"
        case .ulong: return "kotlin.ULong"
        case .ubyte: return "kotlin.UByte"
        case .ushort: return "kotlin.UShort"
        case let .unsignedArray(p, nullable): return "kotlin." + p.kotlinName + "Array" + (nullable ? "?" : "")
        case .int: return "kotlin.Int"
        case .long: return "kotlin.Long"
        case .float: return "kotlin.Float"
        case .double: return "kotlin.Double"
        case .boolean: return "kotlin.Boolean"
        case .unit: return "kotlin.Unit"
        case .string: return "kotlin.String"
        case let .reference(name, _, _):
            let base: String
            if let element = arrayElementType(name) {
                if let primitive = Self.primitiveArrays.first(where: { $0.value == element }) { return "kotlin." + primitive.key }
                return "kotlin.Array<" + kotlinType(element) + ">"
            }
            if let mapped = Self.classMap.referenceTypes[name] { return mapped }
            base = Self.dottedTypeName(name)
            if let arity = classes[name]?.classTypeParameterNames.count, arity > 0 {
                return base + "<" + Array(repeating: "*", count: arity).joined(separator: ", ") + ">"
            }
            // Classfiles do not retain Kotlin nullability without metadata. Use
            // non-null source declarations as the current platform-type approximation.
            return base
        }
    }
    private func mappedJavaException(_ name: String) -> String? {
        Self.classMap.mappedExceptions[name]
    }

    func kotlinSupertypeName(_ name: String) -> String? {
        switch Self.classMap.supertypes[name] {
        case .blocked: return nil
        case let .fixed(kotlin): return kotlin
        case let .whenCovered(kotlin) where activeCoveredNames.contains(name): return kotlin
        case .whenCovered, nil: return Self.dottedTypeName(name)
        }
    }
    /// Binary names use `$` for nested classes; Kotlin source spells them
    /// with dots (`a/b/C$D` -> `a.b.C.D`).
    static func dottedTypeName(_ name: String) -> String {
        name.split(separator: "/").flatMap { $0.split(separator: "$") }
            .map { "`\($0)`" }.joined(separator: ".")
    }

    /// Metadata keeps class names unescaped for lookup and matching; escape
    /// Kotlin keyword segments only when rendering a type into stub source.
    func kotlinKeywordEscapedType(_ type: String) -> String {
        var result = ""
        var index = type.startIndex
        while index < type.endIndex {
            if type[index] == "`" {
                let start = index
                index = type.index(after: index)
                while index < type.endIndex, type[index] != "`" {
                    index = type.index(after: index)
                }
                if index < type.endIndex { index = type.index(after: index) }
                result.append(contentsOf: type[start..<index])
                continue
            }
            let character = type[index]
            guard character.isLetter || character == "_" else {
                result.append(character)
                index = type.index(after: index)
                continue
            }
            let start = index
            var end = index
            while end < type.endIndex {
                let current = type[end]
                guard current.isLetter || current.isNumber || current == "_" || current == "." else { break }
                end = type.index(after: end)
            }
            let token = String(type[start..<end])
            if token.contains(".") {
                result += token.split(separator: ".", omittingEmptySubsequences: false).map { segment in
                    let text = String(segment)
                    return Keyword(rawValue: text) == nil && SoftKeyword(rawValue: text) == nil
                        ? text : "`\(text)`"
                }.joined(separator: ".")
            } else {
                let isKeyword = Keyword(rawValue: token) != nil || SoftKeyword(rawValue: token) != nil
                let followedByWhitespace = end < type.endIndex && type[end].isWhitespace
                let isContextFunctionPrefix = token == "context" && end < type.endIndex && type[end] == "("
                result += isKeyword && !followedByWhitespace && !isContextFunctionPrefix ? "`\(token)`" : token
            }
            index = end
        }
        return result
    }

    private func typeParameterDeclaration(_ info: JVMClassInfo) -> String {
        guard !info.classTypeParameterNames.isEmpty else { return "" }
        let parameters = info.classTypeParameterNames.map { (info.kotlinTypeParameterVariance[$0] ?? "") + "`\($0)`" }
        return "<" + parameters.joined(separator: ", ") + ">"
    }
    /// Supertype reference with type arguments: classfiles erase generic
    /// arguments, so the child's own type parameters are reused when the
    /// arity matches (the usual Java convention) and `kotlin.Any` fills the
    /// rest. `Any` keeps erased bridge members (e.g. `compare(Object, Object)`)
    /// valid overrides, unlike star projections whose captured types cannot
    /// be overridden at all.
    private func supertypeReference(_ name: String, childParams: [String]) -> String? {
        guard let base = kotlinSupertypeName(name) else { return nil }
        let arity = hierarchyClasses[name]?.classTypeParameterNames.count ?? (name == "java/util/List" ? 1 : 0)
        guard arity > 0 else { return base }
        let args = arity == childParams.count && arity > 0
            ? childParams
            : Array(repeating: "kotlin.Any", count: arity)
        return base + "<" + args.joined(separator: ", ") + ">"
    }

    private func inheritsKotlinProperties(_ name: String, visited: Set<String> = []) -> Bool {
        guard !visited.contains(name), let info = classes[name] else { return false }
        if !info.kotlinMemberProperties.isEmpty { return true }
        let parents = [info.superclass].compactMap { $0 } + info.interfaces
        return parents.contains { inheritsKotlinProperties($0, visited: visited.union([name])) }
    }

    /// Covered Kotlin superclasses whose constructors take arguments; stub
    /// subclasses pass `null!!` per parameter (the real constructor only runs
    /// in the original jar's bytecode).
    private static let coveredSuperclassArgumentCounts: [String: Int] = [
        "kotlin/coroutines/AbstractCoroutineContextElement": 1,
        "kotlin/coroutines/AbstractCoroutineContextKey": 2,
    ]

    /// Whether the erased classfile name (slash-separated, `$` for nesting)
    /// is declared by the frontend's bundled sources, either directly or as a
    /// member of a covered top-level class.
    private func coveredSourceSupertype(_ name: String) -> Bool {
        var current = name
        while true {
            if activeCoveredNames.contains(current) { return true }
            guard let dollar = current.lastIndex(of: "$") else { return false }
            current = String(current[..<dollar])
        }
    }

    private func supertypeReference(_ name: String, child: JVMClassInfo) -> String? {
        supertypeReferenceUnescaped(name, child: child).map { kotlinKeywordEscapedType($0) }
    }

    // A Kotlin mutable collection has a Java physical superinterface but
    // a Kotlin classifier in direct-supertype metadata. Preserve the existing
    // read-only projection; otherwise require a unique exact canonical mapping
    // and the physical edge itself, rather than inferring mutability from Java.
    private func mappedCollectionMetadataSupertype(_ name: String, child: JVMClassInfo) -> String? {
        if let readOnly = child.kotlinReadOnlyCollectionSupertypes[name] { return readOnly }
        guard child.hasKotlinMetadata, child.interfaces.contains(name), !child.kotlinSupertypes.isEmpty else { return nil }
        var match: (name: String, source: String)?
        for (short, carrier) in Self.collectionNames where carrier == name {
            guard let source = child.kotlinSupertypes["kotlin/collections/" + short] else { continue }
            guard match == nil else { return nil }
            match = (short, source)
        }
        guard let match, match.name.hasPrefix("Mutable") else { return nil }
        return match.source
    }

    private func supertypeReferenceUnescaped(_ name: String, child: JVMClassInfo) -> String? {
        if name == "java/util/Map", child.name == "java/util/concurrent/ConcurrentMap" {
            let arguments = child.classTypeParameterNames
            return "kotlin.collections.MutableMap<"
                + (arguments.isEmpty ? ["kotlin.Any", "kotlin.Any"] : arguments).joined(separator: ", ")
                + ">"
        }
        if let collection = mappedCollectionMetadataSupertype(name, child: child) { return collection }
        if name == "java/lang/Comparable", let comparable = child.kotlinComparableSupertype { return comparable }
        if let parent = classes[name],
           parent.methods.contains(where: { $0.kotlinFunction?.resultContainsFunctionType == true })
               || inheritsKotlinProperties(name),
           let arguments = child.kotlinParameterizedSupertypes[name],
           let base = kotlinSupertypeName(name) {
            return base + "<" + arguments.joined(separator: ", ") + ">"
        }
        if let arguments = child.kotlinParameterizedSupertypes[name],
           let rewritten = JVMFrameworkClasspathExposureRules.rewriteSupertypeArguments(parent: name, arguments: arguments),
           let base = kotlinSupertypeName(name) {
            return base + "<" + rewritten.joined(separator: ", ") + ">"
        }
        if child.hasKotlinMetadata,
           let arguments = child.kotlinParameterizedSupertypes[name],
           let base = kotlinSupertypeName(name) {
            return base + "<" + arguments.joined(separator: ", ") + ">"
        }
        if name == "kotlin/coroutines/CoroutineContext$Key", let signature = child.genericSignature,
           let prefix = signature.range(of: "L" + name + "<L"),
           let end = signature[prefix.upperBound...].range(of: ";>;") {
            let argument = String(signature[prefix.upperBound..<end.lowerBound])
            if classes[argument] != nil {
                return Self.dottedTypeName(name) + "<" + Self.dottedTypeName(argument) + ">"
            }
        }
        // The supertype is provided by the frontend's bundled sources rather
        // than any classpath jar (e.g. kotlin.coroutines.ContinuationInterceptor
        // for kotlinx-coroutines' CoroutineDispatcher). Render it from the
        // child's Kotlin metadata so type arguments stay exact; covered names
        // without a metadata entry stay dropped instead of degrading to an
        // argument-less raw type.
        if classes[name] == nil, coveredSourceSupertype(name) {
            return child.kotlinSupertypes[name.replacingOccurrences(of: "$", with: ".")]
        }
        // Java class signatures keep `implements Comparable<Instant>`; the
        // erased interface list alone cannot satisfy `T : Comparable<T>`.
        if name == "java/lang/Comparable",
           let comparable = javaSignatureSupertypes(child.genericSignature).first(where: { $0.binary == name }),
           comparable.source.contains("<") {
            return comparable.source
        }
        if let generic = javaGenericSupertype(name, of: child) { return generic.source }
        // The Kotlin metadata supertype tables can decode empty, leaving the
        // erased fallback to fill every argument with `Any`. For Java
        // classfiles the Signature keeps the declared arguments
        // (`implements List<String>`) and Java type arguments are flexible,
        // so stock kotlinc accepts the same programs with or without safe
        // calls; recover them when the child's own type parameters cannot be
        // reused for this supertype. Kotlin classfiles encode argument
        // nullability only in metadata, which the Signature cannot express,
        // so they keep the erased fallback rather than accept programs stock
        // kotlinc rejects.
        if !child.hasKotlinMetadata,
           name != "java/lang/Comparable",
           child.classTypeParameterNames.count != (hierarchyClasses[name]?.classTypeParameterNames.count ?? 0),
           let source = javaSignatureSupertypes(child.genericSignature)
               .first(where: { $0.binary == name })?.source,
           source.contains("<") {
            return source
        }
        if name == "java/lang/Iterable", let base = kotlinSupertypeName(name) { return base + "<kotlin.Any?>" }
        return supertypeReference(name, childParams: child.classTypeParameterNames)
    }

    /// Mapped JDK interfaces can collapse to the same Kotlin supertype (e.g.
    /// SequencedSet and Set both render kotlin.collections.Set), and Kotlin
    /// rejects duplicate supertypes, so keep the first occurrence.
    private func uniqueSupertypes(_ types: [String]) -> [String] {
        var seen = Set<String>()
        return types.filter { seen.insert($0).inserted }
    }

    /// Skip only a leading formal parameter list, preserving failure on an unclosed list.
    private func indexAfterFormalTypeParameters(_ scalars: [Character]) -> Int? {
        guard scalars.first == "<" else { return 0 }
        var depth = 0
        for (index, scalar) in scalars.enumerated() {
            if scalar == "<" { depth += 1 }
            else if scalar == ">" {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
        }
        return nil
    }

    private func javaSignatureType(_ scalars: [Character], _ index: inout Int) -> (source: String, referencedClasses: Set<String>)? {
        guard index < scalars.count else { return nil }
        if let primitive = Self.classMap.primitiveTypes[String(scalars[index])] {
            index += 1
            return (primitive, [])
        }
        switch scalars[index] {
        case "T":
            index += 1
            let start = index
            while index < scalars.count, scalars[index] != ";" { index += 1 }
            guard index < scalars.count else { return nil }
            let name = String(scalars[start..<index])
            index += 1
            return ("`\(name)`", [])
        case "[":
            index += 1
            guard let element = javaSignatureType(scalars, &index) else { return nil }
            if let array = Self.classMap.primitiveArraysOfKotlinTypes[element.source] { return (array, element.referencedClasses) }
            return ("kotlin.Array<\(element.source)>", element.referencedClasses)
        case "L":
            guard let reference = javaSignatureReferenceType(scalars, &index) else { return nil }
            return (reference.source, reference.referencedClasses)
        default:
            return nil
        }
    }

    private func javaSignatureReferenceType(_ scalars: [Character], _ index: inout Int) -> (binary: String, source: String, referencedClasses: Set<String>)? {
        guard index < scalars.count, scalars[index] == "L" else { return nil }
        index += 1
        let nameStart = index
        while index < scalars.count, scalars[index] != "<", scalars[index] != ";" { index += 1 }
        let binary = String(scalars[nameStart..<index])
        guard !binary.isEmpty else { return nil }
        let mapped = Self.classMap.signatureBases[binary]
        var referencedClasses: Set<String> = mapped != nil ? [] : [binary]
        var source = mapped ?? Self.dottedTypeName(binary)
        if index < scalars.count, scalars[index] == "<" {
            index += 1
            var arguments: [String] = []
            while index < scalars.count, scalars[index] != ">" {
                // Use-site projections do not always survive Kotlin's
                // declaration-site variance when Java types are mapped
                // (e.g. java.util.List -> kotlin.collections.List). Keep the
                // erased fallback for wildcard signatures instead.
                if scalars[index] == "*" || scalars[index] == "+" || scalars[index] == "-" { return nil }
                guard let argument = javaSignatureType(scalars, &index) else { return nil }
                referencedClasses.formUnion(argument.referencedClasses)
                arguments.append(argument.source)
            }
            guard index < scalars.count, scalars[index] == ">" else { return nil }
            index += 1
            if !arguments.isEmpty { source += "<" + arguments.joined(separator: ", ") + ">" }
        }
        guard index < scalars.count, scalars[index] == ";" else { return nil }
        index += 1
        return (binary, source, referencedClasses)
    }

    private func javaSignatureSupertypes(_ signature: String?) -> [(binary: String, source: String, referencedClasses: Set<String>)] {
        guard let signature, !signature.isEmpty else { return [] }
        let scalars = Array(signature)
        guard var index = indexAfterFormalTypeParameters(scalars) else { return [] }
        var result: [(binary: String, source: String, referencedClasses: Set<String>)] = []
        while index < scalars.count {
            let referenceStart = index
            guard let reference = javaSignatureReferenceType(scalars, &index) else {
                // An unsupported argument (e.g. a wildcard) makes one supertype
                // unparsable; skip it so later supertypes such as
                // Comparable<Foo> are still visible.
                index = javaSignatureSkipClassType(scalars, from: referenceStart)
                continue
            }
            result.append((reference.binary, reference.source, reference.referencedClasses))
        }
        return result
    }

    private func javaSignatureSkipClassType(_ scalars: [Character], from start: Int) -> Int {
        var index = start
        var depth = 0
        while index < scalars.count {
            switch scalars[index] {
            case "<": depth += 1
            case ">": depth = max(0, depth - 1)
            case ";":
                if depth == 0 { return index + 1 }
            default: break
            }
            index += 1
        }
        return scalars.count
    }

    private func coveredSuperclassReference(_ name: String, child: JVMClassInfo) -> String? {
        guard let signature = child.genericSignature else { return nil }
        let scalars = Array(signature)
        guard var index = indexAfterFormalTypeParameters(scalars) else { return nil }
        guard index < scalars.count, scalars[index] == "L",
              let parsed = signatureClassType(scalars, &index), parsed.binary == name
        else { return nil }
        return parsed.source
    }

    private func signatureClassType(_ scalars: [Character], _ index: inout Int) -> (binary: String, source: String)? {
        guard index < scalars.count, scalars[index] == "L" else { return nil }
        index += 1
        let start = index
        while index < scalars.count, scalars[index] != "<", scalars[index] != ";" { index += 1 }
        let binary = String(scalars[start..<index])
        guard !binary.isEmpty else { return nil }
        var arguments: [String] = []
        if index < scalars.count, scalars[index] == "<" {
            index += 1
            while index < scalars.count, scalars[index] != ">" {
                if scalars[index] == "*" || scalars[index] == "+" || scalars[index] == "-" { return nil }
                guard let argument = signatureTypeSource(scalars, &index) else { return nil }
                arguments.append(argument)
            }
            guard index < scalars.count, scalars[index] == ">" else { return nil }
            index += 1
        }
        guard index < scalars.count, scalars[index] == ";" else { return nil }
        index += 1
        let base = Self.dottedTypeName(binary)
        return (binary, arguments.isEmpty ? base : base + "<" + arguments.joined(separator: ", ") + ">")
    }

    private func signatureTypeSource(_ scalars: [Character], _ index: inout Int) -> String? {
        guard index < scalars.count else { return nil }
        switch scalars[index] {
        case "T":
            index += 1
            let start = index
            while index < scalars.count, scalars[index] != ";" { index += 1 }
            guard index < scalars.count else { return nil }
            let name = String(scalars[start..<index])
            index += 1
            return JVMPortableIdentifier.accepts(name) ? name : nil
        case "L":
            return signatureClassType(scalars, &index)?.source
        default:
            return nil
        }
    }

    private func superclassReference(_ name: String, child: JVMClassInfo) -> String? {
        if let rewritten = frameworkSuperclassReference(name, child: child) {
            return rewritten
        }
        // Covered Kotlin superclasses keep their Kotlin constructor instead of
        // the placeholder no-argument constructor used by ordinary JVM stubs.
        if let argumentCount = Self.coveredSuperclassArgumentCounts[name],
           isCovered(name, covered: activeCoveredNames) {
            let sourceName = name.replacingOccurrences(of: "$", with: ".")
            guard let unescapedType = coveredSuperclassReference(name, child: child)
                ?? child.kotlinSupertypes[sourceName]
                ?? supertypeReference(name, child: child)
            else { return nil }
            let type = kotlinKeywordEscapedType(unescapedType)
            let arguments = Array(repeating: "null!!", count: argumentCount).joined(separator: ", ")
            return type + "(" + arguments + ")"
        }
        // Covered Kotlin superclass (bundled-stdlib source, no jar on the
        // classpath): only constructors with a known arity can be called from
        // the stub.
        guard classes[name] != nil || !coveredSourceSupertype(name) else { return nil }
        guard let type = supertypeReference(name, child: child) else { return nil }
        // The covered class keeps its Kotlin constructor instead of the
        // placeholder no-argument constructor used by ordinary JVM stubs.
        let arguments = name == "kotlin/coroutines/AbstractCoroutineContextElement" ? "null!!" : ""
        return type + "(" + arguments + ")"
    }
    private func isSAM(_ name: String) -> Bool {
        // Annotation's equals, hashCode and toString are redeclared abstract
        // and represented in the Kotlin stub as overrides of Any.
        if name == "java/lang/annotation/Annotation" { return false }
        var members: [String: JVMForeignMethod] = [:], visited: Set<String> = []
        func visit(_ name: String) {
            guard visited.insert(name).inserted, let info = classes[name] else { return }
            for parent in info.interfaces { visit(parent) }
            for method in info.methods where !method.isStatic && !method.isConstructor {
                if ["equals(Ljava/lang/Object;)Z", "hashCode()I", "toString()Ljava/lang/String;"].contains(method.name + method.descriptor) { continue }
                let key = method.name + method.descriptor.prefix(through: method.descriptor.firstIndex(of: ")")!)
                members[key] = method
            }
        }
        visit(name)
        // Count only methods that memberDeclarations can expose. Partial JDK
        // classpaths may omit a method's signature type, in which case the
        // method is intentionally omitted from the generated stub as well.
        let abstracts = members.values.filter { $0.isAbstract && isExposed($0) }
        guard abstracts.count == 1, let sam = abstracts.first else { return false }
        // Getter-shaped members are also emitted as `val` properties; when
        // the single abstract member has that shape the `fun interface`
        // form is rejected, so emit a plain interface instead.
        if sam.parameters.isEmpty,
           (sam.name.hasPrefix("get") && sam.name.count > 3
               || sam.name.hasPrefix("is") && sam.name.count > 2 && sam.result == .boolean) {
            return false
        }
        return true
    }
    func annotationElements(of info: JVMClassInfo) -> [(name: String, type: JVMValueType, defaultValue: JVMAnnotationValue?, isVararg: Bool)] {
        info.methods.compactMap { method in
            guard method.isAbstract, !method.isStatic, !method.isConstructor,
                  method.parameters.isEmpty, method.name != "annotationType",
                  method.result != .unit, JVMPortableIdentifier.accepts(method.name),
                  expose(method.result)
            else { return nil }
            return (method.name, method.result, method.annotationDefault,
                    annotationElementIsVararg(info, name: method.name, type: method.result))
        }
    }

    private func annotationElementKotlinType(_ type: JVMValueType) -> String? {
        switch type {
        case .unit:
            return nil
        case .string, .int, .long, .float, .double, .boolean, .byte, .short, .char:
            return kotlinType(type)
        case let .reference(name, _, _):
            if let annotation = Self.classMap.annotationTypes[name] { return annotation }
            if name.hasPrefix("[") {
                guard let element = arrayElementType(name) else { return nil }
                if element.isNumeric || element == .boolean { return kotlinType(type) }
                guard let elementName = element.referenceName else { return nil }
                let elementType = Self.classMap.annotationTypes[elementName] ?? kotlinType(element)
                return "kotlin.Array<" + elementType + ">"
            }
            return kotlinType(type)
        default:
            return nil
        }
    }

    private func annotationElementIsVararg(_ info: JVMClassInfo, name: String, type: JVMValueType) -> Bool {
        guard type.referenceName?.hasPrefix("[") == true else { return false }
        if info.hasKotlinMetadata { return info.kotlinAnnotationVarargElementNames.contains(name) }
        // Java annotation elements are not vararg in bytecode, but Kotlin maps a
        // lone `value` array element to `vararg` (KUU-4541).
        return name == "value"
    }

    private func annotationVarargElementKotlinType(_ type: JVMValueType) -> String? {
        guard let name = type.referenceName, let element = arrayElementType(name) else { return nil }
        if element.isNumeric || element == .boolean { return kotlinType(element) }
        guard let elementName = element.referenceName else { return nil }
        return Self.classMap.annotationTypes[elementName] ?? kotlinType(element)
    }

    private func annotationClassDeclaration(_ info: JVMClassInfo, short: String, visibility: String = "", indentation: String = "") -> String {
        var lines: [String] = []
        if let marker = info.annotations.first(where: { $0.descriptor == Self.requiresOptInDescriptor }),
           let source = annotationInstanceSource(marker, depth: 0) {
            lines.append("@" + source)
        }
        lines.append("@kotlin.annotation.Retention(kotlin.annotation.AnnotationRetention.\(javaAnnotationRetention(info.annotations)))")
        if info.repeatableAnnotationContainer != nil {
            lines.append("@kotlin.annotation.Repeatable")
        }
        if let targets = kotlinAnnotationTargets(info.annotations) ?? javaAnnotationTargets(info.annotations), !targets.isEmpty {
            lines.append("@kotlin.annotation.Target(" + targets.map { "kotlin.annotation.AnnotationTarget." + $0 }.joined(separator: ", ") + ")")
        }
        let parameters = annotationElements(of: info).enumerated().compactMap { index, element -> String? in
            let type = element.isVararg ? annotationVarargElementKotlinType(element.type) : annotationElementKotlinType(element.type)
            guard let type else { return nil }
            let name = JVMPortableIdentifier.accepts(element.name) ? "`\(element.name)`" : "p\(index)"
            var parameter = (element.isVararg ? "vararg val " : "val ") + name + ": " + type
            // Vararg defaults remain array literals in bytecode metadata; the
            // frontend consumes them directly, while source varargs may omit them.
            // Omitting an annotation vararg already supplies an empty array.
            if let value = element.defaultValue, let rendered = annotationValueSource(value, type: element.type),
               !element.isVararg || rendered != "[]" {                parameter += " = \(rendered)"
            }
            return parameter
        }.joined(separator: ", ")
        // Kotlin generic annotations carry both real classfile binders and
        // typed metadata. Java annotations cannot declare type parameters.
        // Keep the ordinary nominal rendering only when both authorities
        // agree and all declared bounds can be represented.
        var typeParameters = ""
        var constraints = ""
        if info.hasKotlinMetadata, !info.classTypeParameterNames.isEmpty,
           let metadata = kotlinMetadata(info),
           metadata.typeParameters.map(\.name) == info.classTypeParameterNames {
            let bounds = classTypeParameterBounds(info).bounds
            if bounds.count == metadata.typeParameters.reduce(0, { $0 + $1.bounds.count }) {
                typeParameters = typeParameterDeclaration(info)
                if !bounds.isEmpty { constraints = " where " + bounds.joined(separator: ", ") }
            }
        }
        let declaration = visibility + "annotation class `\(short)`" + typeParameters + "(" + parameters + ")" + constraints
        let memberIndentation = indentation + "    "
        var body = nestedClassDeclarations(of: info.name, indentation: memberIndentation)
        let constants = info.fields.compactMap { constantFieldDeclaration($0, sourceName: $0.name) }
        if !constants.isEmpty {
            body += memberIndentation + "companion object {\n"
            for constant in constants { body += memberIndentation + "    " + constant }
            body += memberIndentation + "}\n"
        }
        guard !body.isEmpty else {
            lines.append(declaration)
            return lines.map { indentation + $0 }.joined(separator: "\n") + "\n"
        }
        var result = lines.map { indentation + $0 }.joined(separator: "\n") + "\n"
        result += indentation + declaration + " {\n" + body + indentation + "}\n"
        return result
    }

    private func javaAnnotationRetention(_ annotations: [JVMAnnotation]) -> String {
        guard let retention = annotations.first(where: { $0.descriptor == "Ljava/lang/annotation/Retention;" }),
              case let .enumEntry(_, policy)? = retention.values.first(where: { $0.0 == "value" })?.1
        else { return "BINARY" }
        switch policy {
        case "RUNTIME": return "RUNTIME"
        case "SOURCE": return "SOURCE"
        default: return "BINARY"
        }
    }

    private func kotlinAnnotationTargets(_ annotations: [JVMAnnotation]) -> [String]? {
        guard let target = annotations.first(where: { $0.descriptor == "Lkotlin/annotation/Target;" }) else { return nil }
        var names: [String] = []
        for (name, value) in target.values where name == "allowedTargets" {
            guard case let .array(elements) = value else { continue }
            for element in elements {
                guard case let .enumEntry(_, targetName) = element, !names.contains(targetName) else { continue }
                names.append(targetName)
            }
        }
        return names.isEmpty ? nil : names
    }

    private func javaAnnotationTargets(_ annotations: [JVMAnnotation]) -> [String]? {
        guard let target = annotations.first(where: { $0.descriptor == "Ljava/lang/annotation/Target;" }) else { return nil }
        let mapping: [String: [String]] = [
            "TYPE": ["CLASS"],
            "ANNOTATION_TYPE": ["ANNOTATION_CLASS"],
            "METHOD": ["FUNCTION", "PROPERTY_GETTER", "PROPERTY_SETTER"],
            "CONSTRUCTOR": ["CONSTRUCTOR"],
            "FIELD": ["FIELD"],
            "LOCAL_VARIABLE": ["LOCAL_VARIABLE"],
            "PARAMETER": ["VALUE_PARAMETER"],
            "TYPE_PARAMETER": ["TYPE_PARAMETER"],
            "TYPE_USE": ["TYPE"],
        ]
        var names: [String] = []
        func add(_ value: JVMAnnotationValue) {
            switch value {
            case let .enumEntry(_, name):
                for mapped in mapping[name] ?? [] where !names.contains(mapped) { names.append(mapped) }
            case let .array(elements):
                for element in elements { add(element) }
            default:
                break
            }
        }
        for (_, value) in target.values { add(value) }
        return names.isEmpty ? nil : names
    }

    private func annotationValueSource(_ value: JVMAnnotationValue, type: JVMValueType, depth: Int = 0) -> String? {
        guard depth < 64 else { return nil }
        switch value {
        case let .constant(.int(number)):
            return type == .long ? "\(number)L" : "\(number)"
        case let .constant(.long(number)):
            return number == Int64.min ? "kotlin.Long.MIN_VALUE" : "\(number)L"
        case let .constant(.float(number)):
            guard number.isFinite else { return nil }
            return kotlinFloatLiteral(number)
        case let .constant(.double(number)):
            guard number.isFinite else { return nil }
            return kotlinDoubleLiteral(number)
        case let .constant(.boolean(flag)):
            return flag ? "true" : "false"
        case let .constant(.string(string)):
            return kotlinStringLiteral(string)
        case .constant(.null):
            return nil
        case let .integral(number, tag):
            if tag == 67 { return kotlinCharLiteral(number) }
            return "\(number)"
        case let .enumEntry(descriptor, name):
            guard let typeName = annotationDescriptorTypeName(descriptor) else { return nil }
            return typeName + "." + (JVMPortableIdentifier.accepts(name) ? name : "`\(name)`")
        case let .classType(descriptor):
            if descriptor.hasPrefix("L"), descriptor.hasSuffix(";"),
               let target = hierarchyClasses[String(descriptor.dropFirst().dropLast())],
               target.flags & 0x0001 == 0 {
                // Keep the physical default on the original annotation; a
                // source placeholder cannot reference its inaccessible type.
                return "null!!"
            }
            guard var typeName = kotlinClassLiteralType(descriptor) else { return nil }
            if !descriptor.hasPrefix("["), typeName.hasSuffix("<*>") || typeName.hasSuffix(", *>"),
               let open = typeName.firstIndex(of: "<") {
                typeName = String(typeName[..<open])
            }
            return typeName + "::class"
        case let .annotation(annotation):
            let internalName = String(annotation.descriptor.dropFirst().dropLast())
            if classes[internalName]?.classTypeParameterNames.isEmpty == false { return "null!!" }
            return annotationInstanceSource(annotation, depth: depth + 1)
        case let .array(elements):
            guard let name = type.referenceName, let elementType = arrayElementType(name) else { return nil }
            var rendered: [String] = []
            for element in elements {
                guard let source = annotationValueSource(element, type: elementType, depth: depth + 1) else { return nil }
                rendered.append(source)
            }
            return "[" + rendered.joined(separator: ", ") + "]"
        }
    }

    private func arrayElementType(_ name: String) -> JVMValueType? {
        guard name.hasPrefix("[") else { return nil }
        return try? JVMDescriptor.parse("()" + String(name.dropFirst())).1
    }

    private func annotationInstanceSource(_ annotation: JVMAnnotation, depth: Int) -> String? {
        guard depth < 64, let typeName = annotationDescriptorTypeName(annotation.descriptor) else { return nil }
        let internalName = String(annotation.descriptor.dropFirst().dropLast())
        let elementTypes = classes[internalName].map { info in
            Dictionary(uniqueKeysWithValues: annotationElements(of: info).map { ($0.name, $0.type) })
        } ?? [:]
        var arguments: [String] = []
        for (name, value) in annotation.values {
            let elementType = elementTypes[name] ?? .reference("java/lang/Object", nullable: false)
            guard let rendered = annotationValueSource(value, type: elementType, depth: depth + 1) else { return nil }
            arguments.append(name + " = " + rendered)
        }
        return typeName + "(" + arguments.joined(separator: ", ") + ")"
    }

    private func annotationDescriptorTypeName(_ descriptor: String) -> String? {
        guard descriptor.hasPrefix("L"), descriptor.hasSuffix(";") else { return nil }
        return Self.dottedTypeName(String(descriptor.dropFirst().dropLast()))
    }

    private func kotlinClassLiteralType(_ descriptor: String) -> String? {
        if descriptor.hasPrefix("L"), descriptor.hasSuffix(";") {
            let name = String(descriptor.dropFirst().dropLast())
            let rendered = Self.classMap.annotationTypes[name] ?? kotlinType(.reference(name, nullable: false))
            return rendered.split(separator: "<", maxSplits: 1).first.map(String.init) ?? rendered
        }
        if descriptor.hasPrefix("[") { return kotlinType(.reference(descriptor, nullable: false)) }
        guard let row = Self.classMap.descriptors[descriptor], !row.isVoid else { return nil }
        return row.primitive
    }

    private func kotlinFloatLiteral(_ value: Float) -> String {
        let rendered = String(value)
        return rendered + (rendered.contains(".") || rendered.contains("e") || rendered.contains("E") ? "f" : ".0f")
    }

    private func kotlinDoubleLiteral(_ value: Double) -> String {
        let rendered = String(value)
        return rendered.contains(".") || rendered.contains("e") || rendered.contains("E") ? rendered : rendered + ".0"
    }

    private func kotlinStringLiteral(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case "\0": result += "\\u0000"
            case "$": result += "${'$'}"
            default:
                if scalar.value < 32 || scalar.value == 127 {
                    result += String(format: "\\u%04X", scalar.value)
                } else {
                    result.append(Character(scalar))
                }
            }
        }
        return result + "\""
    }

    private func kotlinCharLiteral(_ value: Int32) -> String? {
        guard let scalar = Unicode.Scalar(UInt32(truncatingIfNeeded: value)) else { return nil }
        switch scalar {
        case "'": return "'\\''"
        case "\\": return "'\\\\'"
        case "\n": return "'\\n'"
        case "\r": return "'\\r'"
        case "\t": return "'\\t'"
        case "\0": return "'\\u0000'"
        default:
            if scalar.value < 32 || scalar.value == 127 { return nil }
            return "'" + String(Character(scalar)) + "'"
        }
    }

    /// Binary class names the frontend already provides: bundled JVM stdlib
    /// sources (which include the JDK platform declarations, scanned after
    /// they are injected) plus synthetic java.* compatibility decls that
    /// `nominalNames` cannot see. java.lang.Object is covered because Kotlin
    /// maps it to Any; java.lang.String stays importable as a classifier while
    /// method signatures still map to kotlin.String. kotlin.*-mapped JDK names
    /// are deliberately NOT covered: the Kotlin declarations are compile-time
    /// views, so the erased classfile still has to come from a stub.
    private func coveredClassNames(in ctx: CompilationContext) throws -> Set<String> {
        var covered = try JVMStdlibCatalog.nominalNames(in: ctx)
        covered.formUnion(Self.syntheticJavaNames)
        covered.insert("java/lang/Object")
        // kotlin.CharSequence is the mapped-type counterpart of
        // java.lang.CharSequence; covering it keeps stub signatures and
        // supertypes on the same Kotlin nominal.
        covered.insert("java/lang/CharSequence")
        // Classfile iterators have the descriptors of the Kotlin mapped
        // interfaces. Share those types so Java implementations participate
        // in Kotlin's Iterable extension resolution.
        covered.formUnion(["java/lang/Iterable", "java/util/Iterator", "java/lang/Comparable"])
        // Java list subinterfaces (e.g. Android's ObservableList) use the
        // same List nominal as generic signatures and Kotlin source.
        covered.insert("java/util/List")
        return covered
    }

    private func isCovered(_ name: String, covered: Set<String>) -> Bool {
        let providedByKotlinRuntime = name.hasPrefix("kotlin/") && !name.hasPrefix("kotlin/uuid/")
            && !requiredLazyClassNames.contains(name)
        return providedByKotlinRuntime || covered.contains(name) || sourceClassNames.contains(name)
            || name.firstIndex(of: "$").map { sourceClassNames.contains(String(name.prefix(upTo: $0))) } == true
    }

    /// Restore an exact direct classfile edge after all eager and lazy member
    /// projections. A source-backed parent needs no inherited method copies;
    /// its existing declaration owns the ordinary member scope.
    private func restoreProjectedSourceSuperclasses() {
        let sourceParents = Set(sourceClasses.values.lazy.filter {
            !$0.isInterface && $0.flags & 0x0010 == 0 && $0.isKotlinFileFacade == nil
        }.map(\.name))
        guard !sourceParents.isEmpty else { return }
        for (name, raw) in hierarchyClasses {
            guard let parent = raw.superclass, hierarchyClasses[parent] == nil,
                  sourceParents.contains(parent), let projectedParent = classes[parent],
                  !projectedParent.isInterface, projectedParent.flags & 0x0010 == 0,
                  let child = classes[name], child.superclass == nil, !child.isInterface,
                  javaGenericSupertype(parent, of: child) != nil else { continue }
            // Include raw edges not yet restored, so the decision doesn't
            // depend on dictionary iteration order even for cyclic input.
            var visited: Set<String> = [name]
            var next: String? = parent
            while let ancestor = next, visited.insert(ancestor).inserted {
                next = classes[ancestor]?.superclass ?? hierarchyClasses[ancestor]?.superclass
            }
            guard next == nil else { continue }
            classes[name]?.superclass = parent
        }
    }

    func inject(into ctx: CompilationContext) throws {
        let covered = try coveredClassNames(in: ctx)
        activeCoveredNames = covered
        var preparedInheritance = Set<String>()
        defer { overrideSignaturesByOwner.removeAll() }
        JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(
            JVMPluginSyntheticDeclarationContext(classpath: self, sourceManager: ctx.sourceManager)
        )
        let projectedMethods = pluginBindings.projectedMethodKeys
        var authoredFacadeMethods = [String: Set<String>]()
        for declaration in try JVMStdlibCatalog.manifest().declarations {
            guard let facade = declaration.runtimeFacade, let methods = declaration.authoredFacadeMethods,
                  let companion = declaration.companionSingletonField,
                  classes[companion.companion] != nil else { continue }
            authoredFacadeMethods[facade, default: []].formUnion(methods)
        }
        let neededLazy = lazyClassNames.isEmpty ? nil : referencedLazyClasses(
            into: ctx, covered: covered, additionalRoots: requiredLazyClassNames, preparedInheritance: &preparedInheritance
        )
        var inheritedMemberTargets = neededLazy ?? []
        // Inner classes are emitted through their outer class's nested
        // declarations rather than referenced by name, so they need their
        // inherited members merged even when only the outer class is needed.
        var pendingInnerOwners = Array(inheritedMemberTargets)
        while let owner = pendingInnerOwners.popLast() {
            for entry in innerClassesByOwner[owner] ?? [] where inheritedMemberTargets.insert(entry.name).inserted {
                pendingInnerOwners.append(entry.name)
            }
        }
        // Most reachable classes already materialized their inherited signatures
        // before closure traversal. Only skipped nested declarations still need
        // the original late materialization.
        inheritedMemberTargets.subtract(preparedInheritance)
        importInheritedMembers(for: inheritedMemberTargets)
        restoreProjectedSourceSuperclasses()
        for projection in JVMFrameworkClasspathExposureRules.importedPropertyProjections {
            guard let registered = try projection.register(in: self, sourceManager: ctx.sourceManager) else { continue }
            kotlinFacadeGetters[registered.file] = [registered.getter]
        }
        for info in classes.values.sorted(by: { $0.name < $1.name }) {
            guard innerClassMetadata[info.name] == nil else { continue }
            // The frontend's Kotlin/JDK mapped declarations carry generic source
            // types. Importing the same erased class again would shadow them.
            if isCovered(info.name, covered: covered) { continue }
            let isLazy = lazyClassNames.contains(info.name)
            let projection = JVMFrameworkClasspathExposureRules.nominalProjection(info, in: self)
            if isLazy, projection?.isOpaqueInterface != true, neededLazy?.contains(info.name) != true { continue }
            let parts = info.name.split(separator: "/").map(String.init)
            guard let short = parts.last else { throw JVMClassfileFormatError() }
            let package = parts.dropLast().map { "`\($0)`" }.joined(separator: ".")
            var source = package.isEmpty ? "" : "package \(package)\n"
            let own = info.methods.filter(isExposed)
            let statics = own.filter {
                $0.isStatic && !projectedMethods.contains($0.owner + "." + $0.name + $0.descriptor)
            }
            let facadeFunctions = authoredFacadeMethods[info.name].map { authored in
                statics.filter { !authored.contains($0.name + $0.descriptor) }
            } ?? statics
            let topLevelProperties = info.kotlinTopLevelProperties.filter {
                !JVMFrameworkClasspathExposureRules.replacesImportedProperty($0.source, getter: $0.getter)
                    && JVMFrameworkClasspathExposureRules.exposesTopLevelProperty($0.source, getter: $0.getter, owner: info, in: self)
                    && $0.getter.parameters.allSatisfy(exposeSuspendType) && exposeSuspendType($0.getter.result)
            }
            let metadata = kotlinMetadata(info)
            let typeAliases = metadata?.typeAliases ?? []
            let isFileFacade = info.isKotlinFileFacade == true
            if info.flags & 0x4000 != 0 {
                source += enumDeclaration(info, name: short)
            } else if let projection {
                source += projection.render(name: short, functionDeclaration: { functionDeclaration($0) })
            } else if isFileFacade {
                // The facade class itself stays importable: `import api.HelloKt`
                // resolves the nominal and `HelloKt.member(...)` reaches its
                // statics through the companion, matching Kotlin/JVM. A public
                // typealias with the facade name owns that classifier instead.
                let hasFacadeNameAlias = typeAliases.contains { $0.isPublic && $0.name == short }
                if !hasFacadeNameAlias {
                    source += "class `\(short)` private constructor() {\n"
                    if !statics.isEmpty {
                        source += "companion object {\n"
                        for method in statics {
                            source += "external " + functionDeclaration(method, asFacadeMember: true) + "\n"
                        }
                        source += "}\n"
                    }
                    source += "}\n"
                }
                for method in facadeFunctions {
                    if let suspend = method.kotlinSuspendFunction, method.kotlinFunction == nil {
                        source += "external " + functionDeclaration(method, asExtension: suspend.receiverIsNullable != nil) + "\n"
                        continue
                    }
                    let projection = JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .fileFacade)
                    let defaults = projection?.hasDefaultArguments == true
                        || info.isKotlinFileFacade == true && defaultArgumentMethod(for: method, in: info) != nil
                    let annotation = projection?.annotationPrefix ?? ""
                    source += annotation + "external " + functionDeclaration(method, acceptsDefaults: defaults) + "\n"

                }
                for field in info.fields {
                    if let name = info.kotlinTopLevelConstants[field.name],
                       let declaration = constantFieldDeclaration(field, sourceName: name) {
                        source += declaration
                    }
                }
                for (property, getter) in topLevelProperties {
                    let receiver = property.receiver.map { kotlinKeywordEscapedType($0) + "." } ?? ""
                    let annotation = JVMFrameworkClasspathExposureRules.propertySourceAnnotation(getter, role: .fileFacade) ?? ""
                    let (generics, whereClause) = kotlinTypeParameterSyntax(property.typeParameters)
                    source += "val \(generics)\(receiver)`\(property.name)`: \(kotlinKeywordEscapedType(property.result))\(whereClause) \(annotation)get() = null!!\n"
                }
                for alias in typeAliases {
                    if let declaration = typeAliasDeclaration(alias, metadata: metadata) {
                        source += declaration
                    }
                }
            } else {
                if info.flags & 0x2000 != 0 {
                    source += annotationClassDeclaration(info, short: short)
                } else {
                let isObjectStub = info.isKotlinObject
                if isObjectStub {
                    source += "object `\(short)`"
                } else if info.isInterface {
                    source += interfaceKeyword(info) + " `\(short)`"
                    source += typeParameterDeclaration(info)
                }
                else {
                    source += classKeyword(info)
                    source += "`\(short)`"
                    source += typeParameterDeclaration(info)
                    source += " "
                    source += own.contains(where: { $0.isConstructor && $0.parameters.isEmpty && !$0.isProtected })
                        ? "()" : "protected constructor()"
                }
                source += nominalSupertypeClause(info, permitsMetadataComparable: true)
                source += " {\n"
                let rendered = renderMemberDeclarations(info: info,
                    exposedMembers: own.filter { $0.kotlinSuspendFunction?.receiverIsNullable == nil },
                    metadata: metadata, allowsCompanion: JVMFrameworkClasspathExposureRules.allowsNominalCompanion(info),
                    projectsKotlinObject: isObjectStub)
                source += rendered.source
                for alias in typeAliases {
                    if let declaration = typeAliasDeclaration(alias, metadata: metadata) {
                        source += declaration
                    }
                }
                if let propertySource = JVMFrameworkClasspathExposureRules.supplementalPropertyProjection(info, in: self)?.source {
                    source += propertySource
                }
                if let projection = rendered.supplementalMethod {
                    source += projection.source
                }
                source += nestedClassDeclarations(of: info.name)
                source += "}\n"
                }
            }
            let path = "<kswiftk-jvm-import>/" + info.name + ".kt"
            guard !ctx.sourceManager.containsFile(path: path) else { throw JVMClassfileFormatError() }
            guard let file = ctx.sourceManager.addGeneratedJVMDeclaration(
                path: path, contents: Data(source.utf8), provenance: .importedClassfile
            ) else { throw JVMClassfileFormatError() }
            sourceClasses[file] = info
            declarationFiles.insert(file)
            if info.isKotlinFileFacade == true {
                kotlinFacadeMethods[file] = facadeFunctions
                if !topLevelProperties.isEmpty {
                    kotlinFacadeGetters[file] = topLevelProperties.map(\.getter)
                }
            }
        }
        JVMFrameworkClasspathExposureRules.finalizeSyntheticDeclarations(
            JVMPluginSyntheticDeclarationContext(classpath: self, sourceManager: ctx.sourceManager)
        )
    }

    /// Whether the classfile hierarchy reaches `java.util.Collection` or
    /// `java.util.Map`, the contracts Kotlin exposes with a `size` property.
    func isJavaCollectionOrMapClass(_ name: String) -> Bool {
        Self.reachesJavaHierarchy(name, in: hierarchyClasses, target: .collectionOrMap)
    }

    /// Member declarations shared by top-level stubs and nested-class shells:
    /// constructors, methods, synthesized properties, and the statics
    /// companion. Emitted without indentation; Kotlin is brace-delimited.
    private func staticCompanionObjectName(for info: JVMClassInfo) -> String? {
        let nestedNames = Set((innerClassesByOwner[info.name] ?? []).compactMap(\.innerName))
        guard nestedNames.contains("Companion") else { return nil }
        var name = "__JvmStaticMembers"
        var suffix = 1
        while nestedNames.contains(name) {
            name = "__JvmStaticMembers\(suffix)"
            suffix += 1
        }
        return name
    }

    private func memberDeclarations(info: JVMClassInfo, members: [JVMForeignMethod], allowsCompanion: Bool = true, projectsKotlinObject: Bool = false) -> String {
        let metadata = kotlinMetadata(info)
        let own = members.filter { $0.kotlinSuspendFunction?.receiverIsNullable == nil && isExposed($0) }
        return renderMemberDeclarations(info: info, exposedMembers: own, metadata: metadata,
            allowsCompanion: allowsCompanion, projectsKotlinObject: projectsKotlinObject).source
    }

    // Top-level projection has already checked exposure before rendering its
    // nominal header. Callers supply that ordered, receiver-filtered view.
    // Return the selected supplemental method with its suppressed member view
    // so the top-level caller appends the same projection after aliases.
    private func renderMemberDeclarations(info: JVMClassInfo, exposedMembers own: [JVMForeignMethod],
        metadata: JVMKotlinClassMetadata?, allowsCompanion: Bool, projectsKotlinObject: Bool)
        -> (source: String, supplementalMethod: JVMClasspathSupplementalMethodProjection?) {
        // The class graph has finished its inherited-member projection
        // before source rendering. Reuse the owner's exact hierarchy result
        // on demand instead of traversing it again for each member.
        var concurrentMapOwner: Bool?
        func ownerIsConcurrentMap() -> Bool {
            if let concurrentMapOwner { return concurrentMapOwner }
            let value = isJavaConcurrentMapClass(info.name)
            concurrentMapOwner = value
            return value
        }

        let statics = own.filter { $0.isStatic && !isLoweredValueClassMember($0) }
        let kotlinProperties = info.isInterface ? kotlinMetadata(info)?.properties ?? [] : []
        func isKotlinPropertyAccessor(_ method: JVMForeignMethod) -> Bool {
            kotlinProperties.contains { $0.getter == method.name || $0.setter == method.name }
        }
        let companion = allowsCompanion ? kotlinCompanion(of: info) : nil
        func isDefaultOverload(_ method: JVMForeignMethod, in owner: JVMClassInfo) -> Bool {
            // Kotlin sees only the declaration in metadata. The shorter
            // @JvmOverloads entry is for Java callers and has no named slots.
            guard method.kotlinFunction == nil,
                  method.annotations.contains(where: { $0.descriptor == "Lkotlin/jvm/JvmOverloads;" }) else { return false }
            return owner.methods.contains {
                $0.name == method.name && $0.parameters.count > method.parameters.count
                    && $0.result.descriptor == method.result.descriptor
                    && defaultArgumentMethod(for: $0, in: owner) != nil
            }
        }
        // Covered Java supertypes render as Kotlin mapped types whose
        // member names differ from the erased classfile signatures; bridge
        // the differences explicitly (see kotlinSupertypeName).
        let inherited = javaAncestry.parents(of: info)
        let numberBridged = !info.isInterface && inherited.contains(.number)
        let charSequenceBridged = inherited.contains(.charSequence)
        let appendableBridged = inherited.contains(.appendable)
        /// kotlin.CharSequence's `get(index: Int): Char` member: either the
        /// classfile's own `get(int)` or a synthesized delegate over `charAt`.
        func isCharSequenceGet(_ method: JVMForeignMethod) -> Bool {
            method.name == "get" && method.parameters.count == 1
                && kotlinType(method.parameters[0]) == "kotlin.Int"
                && kotlinType(method.result) == "kotlin.Char"
        }
        /// The three kotlin.text.Appendable members, matched on erased
        /// parameter types so unrelated `append` overloads stay plain.
        func isAppendableMember(_ method: JVMForeignMethod) -> Bool {
            let types = method.parameters.map { kotlinType($0) }
            return (types.count == 1 && ["kotlin.Char", "kotlin.CharSequence"].contains(types[0]))
                || (types.count == 3 && types[0] == "kotlin.CharSequence" && types[1] == "kotlin.Int" && types[2] == "kotlin.Int")
        }
        // Java collection/map contracts expose `size()` to Kotlin as the
        // read-only `size` property. Keep the erased `size()` method callable
        // as well, matching the existing JavaBeans dual-access shape.
        func isJavaCollectionSizeMethod(_ method: JVMForeignMethod) -> Bool {
            guard method.name == "size", !method.isStatic, !method.isConstructor,
                  method.parameters.isEmpty, kotlinType(method.result) == "kotlin.Int"
            else { return false }
            return isJavaCollectionOrMapClass(method.owner)
        }
        /// JavaBeans accessor shape: `getX()` -> property `x` with candidate
        /// setter `setX`; Java `isX()` -> property `isX` with setter `setX`.
        func propertyShape(_ method: JVMForeignMethod) -> (name: String, setterName: String?)? {
            guard method.kotlinSuspendFunction == nil, method.genericResultParameter == nil else { return nil }
            let declaringOwner = declaringClass(for: method) ?? info
            let isJavaDeclaration = declaringOwner.isKotlinFileFacade == nil && !declaringOwner.hasKotlinMetadata
            // Java synthetic properties require a value-producing getter.
            // Kotlin's own metadata remains authoritative for Kotlin members.
            if isJavaDeclaration && method.result == .unit { return nil }
            if ownerIsConcurrentMap() {
                switch method.name {
                case "keySet": return ("keys", nil)
                case "values": return ("values", nil)
                case "entrySet": return ("entries", nil)
                default: break
                }
            }
            if isJavaCollectionSizeMethod(method) { return ("size", nil) }
            if method.name.hasPrefix("get"), method.name.count > 3 {
                let suffix = String(method.name.dropFirst(3))
                guard let name = Self.javaGetterPropertyName(method.name) else { return nil }
                return (name, "set" + String(suffix.prefix(1)).uppercased() + suffix.dropFirst())
            }
            if method.name.hasPrefix("is"), method.name.dropFirst(2).first?.isUppercase == true,
               method.result == .boolean || isJavaDeclaration {
                return (method.name, "set" + method.name.dropFirst(2))
            }
            return nil
        }
        /// Pairs Java `getX()`/`setX(v)` methods into Kotlin `var` properties.
        /// The JVM emitter binds accesses to the classfile methods directly.
        func memberKey(_ method: JVMForeignMethod) -> String { method.name + method.descriptor }
        // Kotlin exposes array getters paired with Java varargs setters as
        // read-only properties. The varargs method remains callable directly.
        func matchesSetter(_ method: JVMForeignMethod, name: String, type: String) -> Bool {
            method.kotlinSuspendFunction == nil && !method.isConstructor && !method.isStatic && !method.isVarargs && method.name == name
                && method.parameters.count == 1 && kotlinType(method.parameters[0]) == type
        }
        // Keep small owners and the first query on the direct path. Once a
        // larger owner repeats a setter search, bucket its existing method
        // indices by name in their original order without copying carriers.
        // The caller's exact setter predicate still decides eligibility.
        var searchedOwnSetter = false
        var ownMethodsByName: [String: [Int]]?
        func firstOwnSetter(_ name: String, matching predicate: (JVMForeignMethod) -> Bool) -> JVMForeignMethod? {
            guard own.count >= 10 else { return own.first(where: predicate) }
            if ownMethodsByName == nil {
                guard searchedOwnSetter else {
                    searchedOwnSetter = true
                    return own.first(where: predicate)
                }
                ownMethodsByName = Dictionary(grouping: own.indices) { own[$0].name }
            }
            for index in ownMethodsByName?[name] ?? [] where predicate(own[index]) {
                return own[index]
            }
            return nil
        }
        var pairedGetters: Set<String> = []
        for getter in own where !getter.isConstructor && !getter.isStatic
            && getter.parameters.isEmpty {
            guard let setterName = propertyShape(getter)?.setterName else { continue }
            let getterType = kotlinType(getter.result)
            if firstOwnSetter(setterName, matching: {
                matchesSetter($0, name: setterName, type: getterType)
            }) != nil {
                pairedGetters.insert(memberKey(getter))
            }
        }
        // Interface stubs render abstract accessors as abstract properties and
        // Java default accessors as concrete ones, so concrete classes must
        // implement the abstract requirements — including members the classfile
        // simply lacks (android.jar's java.time stubs are incomplete). Collect
        // the transitive interface property requirements; the getter loop
        // consults them for mutability and a later pass emits `override` stubs
        // for properties nothing implements.
        struct PropertyRequirement { var type: String; var isVar: Bool }
        var requiredProps: [String: PropertyRequirement] = [:]
        var requiredVisited: Set<String> = []
        func collectRequiredProperties(_ interfaceName: String) {
            guard requiredVisited.insert(interfaceName).inserted,
                  let iinfo = classes[interfaceName] else { return }
            for method in iinfo.methods where !method.isStatic && !method.isConstructor
                && method.parameters.isEmpty && expose(method.result)
                && JVMPortableIdentifier.accepts(method.name) {
                guard let shape = propertyShape(method) else { continue }
                let isVar = shape.setterName.map { setterName in
                    let getterType = kotlinType(method.result)
                    return iinfo.methods.contains {
                        matchesSetter($0, name: setterName, type: getterType)
                    }
                } ?? false
                let known = requiredProps[shape.name]
                requiredProps[shape.name] = PropertyRequirement(
                    type: known?.type ?? kotlinType(method.result),
                    isVar: known?.isVar == true || isVar
                )
            }
            for parent in iinfo.interfaces { collectRequiredProperties(parent) }
        }
        if !info.isInterface {
            for interfaceName in info.interfaces { collectRequiredProperties(interfaceName) }
        }
        func ancestorHasSetter(_ setterName: String, type: String, startingAt owner: String? = nil) -> Bool {
            var visited: Set<String> = [info.name]
            var next = owner ?? info.superclass
            while let name = next, visited.insert(name).inserted, let sup = classes[name] {
                if sup.methods.contains(where: {
                    matchesSetter($0, name: setterName, type: type)
                }) { return true }
                next = sup.superclass
            }
            return false
        }
        /// Java can narrow a getter's return type while keeping the inherited
        /// setter. Keep the inherited Kotlin property type and the narrower
        /// Java method signature available independently.
        func inheritsWiderMutableProperty(
            _ getter: JVMForeignMethod, propertyName: String, setterName: String, type: String
        ) -> Bool {
            var visited: Set<String> = [info.name]
            var next = info.superclass
            while let name = next, visited.insert(name).inserted, let parent = classes[name] {
                next = parent.superclass
                guard !isCovered(name, covered: activeCoveredNames),
                      !parent.methods.contains(where: { !$0.isStatic && $0.name == propertyName }),
                      let inherited = parent.methods.first(where: {
                          !$0.isStatic && $0.name == getter.name && $0.parameters.isEmpty
                              && expose($0.result) && propertyShape($0) != nil
                      }) else { continue }
                let inheritedType = kotlinType(inherited.result)
                if inheritedType != type, ancestorHasSetter(setterName, type: inheritedType, startingAt: name) {
                    return true
                }
            }
            return false
        }
        var source = ""
        var exposedKotlinProperties = info.kotlinMemberProperties.filter { exposeSuspendType($0.value.getter.result) }
        var inheritedKotlinGetters: Set<String> = []
        func specialize(_ type: String, substitutions: [String: String]) -> String {
            // Metadata renders every type parameter as a quoted identifier.
            // Replace whole tokens in one pass, since an argument can contain
            // one of the child's own type parameters.
            let tokens = type.split(separator: "`", omittingEmptySubsequences: false)
            return tokens.enumerated().map { index, token in
                guard index % 2 != 0 else { return String(token) }
                return substitutions[String(token)] ?? "`\(token)`"
            }.joined()
        }
        func propertyParents(of child: JVMClassInfo, substitutions: [String: String]) -> [(String, [String: String])] {
            ([child.superclass].compactMap { $0 } + child.interfaces).map { name in
                let parameters = classes[name]?.classTypeParameterNames ?? []
                let arguments = child.kotlinParameterizedSupertypes[name]
                    ?? (parameters.count == child.classTypeParameterNames.count
                        ? child.classTypeParameterNames.map { "`\($0)`" }
                        : Array(repeating: "kotlin.Any", count: parameters.count))
                let bindings = Dictionary(uniqueKeysWithValues: zip(parameters, arguments.map {
                    specialize($0, substitutions: substitutions)
                }))
                return (name, bindings)
            }
        }
        var pendingPropertyParents = propertyParents(of: info, substitutions: [:])
        var visitedPropertyParents: Set<String> = []
        while let (name, substitutions) = pendingPropertyParents.popLast() {
            guard visitedPropertyParents.insert(name).inserted, let parent = classes[name] else { continue }
            pendingPropertyParents += propertyParents(of: parent, substitutions: substitutions)
            for (propertyName, property) in parent.kotlinMemberProperties where property.getter.isAbstract {
                guard let getter = own.first(where: {
                    !$0.isStatic && $0.parameters.isEmpty && $0.name == property.getter.name
                        && exposeSuspendType($0.result)
                }) else { continue }
                inheritedKotlinGetters.insert(memberKey(getter))
                if exposedKotlinProperties[propertyName] == nil {
                    let type = getter.result.descriptor == property.getter.result.descriptor
                        ? specialize(property.sourceType, substitutions: substitutions) : kotlinType(getter.result)
                    exposedKotlinProperties[propertyName] = (
                        getter, nil, property.hiddenSetter, property.isVar, type
                    )
                }
            }
        }
        // Only an actual named accessor of an admitted metadata property is
        // suppressed; an ordinary annotated function or a same-named method
        // in another owner must remain callable. Avoid name-based JavaBeans
        // aliases for the explicitly named physical getter.
        func isExplicitlyNamedPropertyAccessor(_ method: JVMForeignMethod) -> Bool {
            guard method.hasExplicitJvmNameAnnotation else { return false }
            func matches(_ candidate: JVMForeignMethod?) -> Bool {
                candidate?.owner == method.owner && candidate?.name == method.name
                    && candidate?.descriptor == method.descriptor
            }
            return exposedKotlinProperties.values.contains { matches($0.getter) || matches($0.setter) }
        }
        let instanceFields = info.fields.compactMap { field -> (JVMForeignField, JVMValueType)? in
            guard info.isRuntimeInstanceField(field), JVMPortableIdentifier.accepts(field.name),
                  let type = try? JVMDescriptor.parse("()" + field.descriptor).1, exposeSuspendType(type)
            else { return nil }
            return (field, type)
        }
        let instanceFieldNames = Set(instanceFields.map { $0.0.name })
        let loweredConstructors = info.kotlinLoweredConstructors.filter { candidate in
            candidate.entry.parameters.prefix(candidate.source.parameters.count).allSatisfy(exposeSuspendType)
        }
        let loweredDescriptors = Set(loweredConstructors.map { $0.entry.descriptor })
        for method in own where !projectsKotlinObject && method.isConstructor && !method.parameters.isEmpty && !loweredDescriptors.contains(method.descriptor) {
            let genericTypes = javaGenericTypes(method)
            let types = genericTypes?.typeParameters.isEmpty == true ? genericTypes?.parameters : nil
            source += (method.isProtected ? "protected " : "") + "constructor("
                + parameters(method, javaTypes: types) + ") : this() {}\n"
        }
        for (constructor, _, defaults) in loweredConstructors where !projectsKotlinObject {
            let declarations = constructor.parameters.map { parameter in
                let defaultValue = parameter.hasDefaultValue && defaults != nil ? " = null!!" : ""
                return "`\(parameter.name!)`: " + kotlinKeywordEscapedType(parameter.sourceType) + defaultValue
            }
            source += constructor.visibility + "constructor(" + declarations.joined(separator: ", ") + ") : this() {}\n"
        }
        for (constructor, adapter) in info.kotlinValueClassConstructors where !projectsKotlinObject && adapter.parameters.allSatisfy(exposeSuspendType) {
            let declarations = constructor.parameters.compactMap { parameter in
                parameter.name.map { "`\($0)`: " + kotlinKeywordEscapedType(parameter.sourceType) }
            }
            source += "constructor(" + declarations.joined(separator: ", ") + ") : this() {}\n"
        }
        for method in own where isLoweredValueClassMember(method) {
            if method.kotlinFunction?.valueOperatorParameterDescriptors != nil,
               info.kotlinComparableSupertype != nil, method.sourceName == "compareTo" {
                source += "override "
            }
            source += "external " + functionDeclaration(method) + "\n"
        }
        let supplementalMethod = JVMFrameworkClasspathExposureRules.supplementalMethodProjection(info, in: self)
        for method in own where !method.isConstructor && !method.isStatic && !isKotlinPropertyAccessor(method)
            && !isExplicitlyNamedPropertyAccessor(method) {
            if supplementalMethod?.replaces(method) == true { continue }
            if inheritedKotlinGetters.contains(memberKey(method)) { continue }
            if let getter = exposedKotlinProperties[method.name]?.getter,
               getter.descriptor == method.descriptor || method.composePropertyABI(hasReceiver: false) {
                continue
            }
            var overrides = overridesParent(method, in: info)
            if activeCoveredNames.contains("java/lang/Iterable"),
               method.name == "iterator", method.parameters.isEmpty,
               method.result.referenceName == "java/util/Iterator", inherited.contains(.iterable) {
                overrides = true
            }
            if !overrides, method.kotlinFunction?.resultContainsFunctionType == true,
               !info.kotlinParameterizedSupertypes.isEmpty {
                // A generic callback override can have a specialized JVM
                // descriptor. Its bridge still matches the erased parent.
                overrides = info.bridgeMethods.contains { bridge in
                    bridge.name == method.name && bridge.parameters.count == method.parameters.count
                        && bridge.result.descriptor == method.result.descriptor
                        && overridesParent(bridge, in: info)
                }
            }
            if charSequenceBridged, method.name == "subSequence" { overrides = true }
            if charSequenceBridged, isCharSequenceGet(method) { overrides = true }
            if appendableBridged, isAppendableMember(method) { overrides = true }
            let projection = JVMFrameworkClasspathExposureRules.functionSourceProjection(method, role: .nominalMember)
            if let projection {
                source += projection.annotationPrefix
            }
            if method.isProtected { source += "protected " }
            if !info.isInterface && method.isFinal { source += "final " }
            source += overrides ? "override " : ""
            if !info.isInterface { source += overrides || method.isFinal ? "" : "open " }
            // Parents may still have erased classpath signatures.
            let usesErasedOverride = overrides
                && (method.kotlinFunction?.isGenericFinalGetter == true || method.kotlinFunction?.hasStableFinalParameters == true)
            let usesKotlinMetadata = !usesErasedOverride
            let needsGetOperator = method.sourceName == "get" && method.sourceParameters.count == 1
                && method.kotlinFunction?.isOperator != true
            let kotlinDeclaresOperator = needsGetOperator && usesKotlinMetadata
                && kotlinFunction(method)?.isOperator == true
            let needsIteratorOperator = method.kotlinFunction?.isOperator != true
                && method.sourceName == "iterator" && method.sourceParameters.isEmpty
                && method.result.referenceName == "java/util/Iterator" && inherited.contains(.iterable)
                && !(usesKotlinMetadata && kotlinFunction(method)?.isOperator == true)
            if (needsGetOperator && !kotlinDeclaresOperator) || needsIteratorOperator {
                source += "operator "
            }
            if !info.isInterface { source += "external " }
            let javaTypeParameterResult: String? = {
                guard usesKotlinMetadata, method.kotlinSuspendFunction == nil,
                      ownerIsConcurrentMap(), method.name == "get",
                      method.sourceParameters.count == 1,
                      method.descriptor == "(Ljava/lang/Object;)Ljava/lang/Object;" else { return nil }
                let value = info.classTypeParameterNames.count > 1 ? info.classTypeParameterNames[1] : "kotlin.Any"
                return value + "?"
            }()
            source += functionDeclaration(
                method,
                acceptsDefaults: !usesErasedOverride
                    && (projection?.hasDefaultArguments == true || defaultArgumentMethod(for: method, in: info) != nil),
                usesKotlinMetadata: usesKotlinMetadata,
                forcedResult: (usesErasedOverride ? covariantKotlinSelfOverrideResult(method, owner: info) : nil)
                    ?? javaTypeParameterResult
            )
            if info.isInterface, !method.isAbstract || kotlinFunction(method)?.isAbstract == false {
                source += method.sourceResult == .unit ? " {}" : " = null!!"
                // A default method with a primitive result still has a
                // Nothing-typed stub body; it is never emitted or executed.
            }
            source += "\n"
        }
        for getter in own where !getter.isConstructor && !getter.isStatic && getter.parameters.isEmpty {
            guard !isExplicitlyNamedPropertyAccessor(getter), let shape = propertyShape(getter) else { continue }
            let kotlinProperty = kotlinProperties.first { $0.getter == getter.name }
            let propertyName = shape.name
            guard JVMPortableIdentifier.accepts(propertyName),
                  !info.kotlinHiddenProperties.contains(propertyName),
                  !inheritedKotlinGetters.contains(memberKey(getter)),
                  exposedKotlinProperties[propertyName] == nil,
                  !instanceFieldNames.contains(propertyName),
                  !own.contains(where: {
                      !$0.isStatic && !$0.isConstructor && $0.name == propertyName
                          && memberKey($0) != memberKey(getter)
                  }) else { continue }
            let erasedType = kotlinType(getter.result)
            let genericType = javaGenericTypes(getter)?.result
            // Matching getter and setter signatures constitute a single
            // generic property. Keep the erased view if the setter differs.
            let hasGenericSetter = shape.setterName.map { name in
                firstOwnSetter(name, matching: { method in
                    matchesSetter(method, name: name, type: erasedType)
                        && javaGenericTypes(method)?.parameters.first == genericType
                }) != nil
            } == true
            let canUseGenericType = !overridesParent(getter, in: info)
                && (hasGenericSetter || !pairedGetters.contains(memberKey(getter))
                    && shape.setterName.map({ !ancestorHasSetter($0, type: erasedType) }) != false
                    && requiredProps[propertyName]?.isVar != true)
            var propertyType = canUseGenericType ? genericType ?? erasedType : erasedType
            if ownerIsConcurrentMap() {
                let typeParameters = info.classTypeParameterNames
                let key = typeParameters.count > 0 ? typeParameters[0] : "kotlin.Any"
                let value = typeParameters.count > 1 ? typeParameters[1] : "kotlin.Any"
                switch (getter.name, propertyName) {
                case ("keySet", "keys"):
                    propertyType = "kotlin.collections.MutableSet<\(key)>"
                case ("values", "values"):
                    propertyType = "kotlin.collections.MutableCollection<\(value)>"
                case ("entrySet", "entries"):
                    propertyType = "kotlin.collections.MutableSet<kotlin.collections.MutableMap.MutableEntry<\(key), \(value)>>"
                default:
                    break
                }
            }
            if let setterName = shape.setterName,
               inheritsWiderMutableProperty(getter, propertyName: propertyName, setterName: setterName, type: propertyType) {
                continue
            }
            var modifiers = ""
            if getter.isProtected && !info.isInterface { modifiers += "protected " }
            if !info.isInterface && getter.isFinal { modifiers += "final " }
            let isConcurrentMapView = ownerIsConcurrentMap()
                && ["keys", "values", "entries", "size"].contains(propertyName)
            if isConcurrentMapView { modifiers += "override " }
            else if overridesParent(getter, in: info) { modifiers += "override " }
            else if !info.isInterface && !getter.isFinal { modifiers += "open " }
            if info.isInterface {
                // Abstract: a concrete interface property would make every
                // diamond inherit two implementations (KSWIFTK-SEMA-0171).
                // Java default accessors are already concrete in the classfile,
                // so keep their Kotlin projection concrete as well. A concrete
                // Java getter with an abstract setter still exposes a mutable
                // property: accesses bind to the classfile accessors while the
                // abstract setter remains a function requirement.
                let setter = shape.setterName.flatMap { setterName in
                    firstOwnSetter(setterName, matching: { matchesSetter($0, name: setterName, type: propertyType) })
                }
                let kind = setter != nil ? "var" : "val"
                let hasConcreteAccessors = !getter.isAbstract && (setter == nil || setter?.isAbstract == false)
                let concreteJavaProjection = metadata == nil && !getter.isAbstract
                if kotlinProperty?.isAbstract == false || hasConcreteAccessors || concreteJavaProjection {
                    source += modifiers + kind + " `\(propertyName)`: \(propertyType) get() = null!!"
                    if kind == "var" { source += " set(value) {}" }
                    source += "\n"
                } else {
                    source += modifiers + kind + " `\(propertyName)`: \(propertyType)\n"
                }
                continue
            }
            // Accessors are declarations for Sema. Placeholder bodies avoid
            // re-resolving Java calls throughout generated SDK stubs.
            let isVar = pairedGetters.contains(memberKey(getter))
                || shape.setterName.map { ancestorHasSetter($0, type: propertyType) } == true
                || requiredProps[propertyName]?.isVar == true
            if isVar {
                source += modifiers + "var `\(propertyName)`: \(propertyType) get() = null!! set(value) {}\n"
            } else {
                source += modifiers + "val `\(propertyName)`: \(propertyType) get() = null!!\n"
            }
        }
        func isMutableField(_ name: String, getter: JVMForeignMethod) -> Bool {
            guard getter.isAccessorlessField, info.kotlinFieldProperties[name]?.isVar == true else { return false }
            if info.fields.contains(where: { $0.name == name && $0.descriptor == getter.result.descriptor }) { return true }
            guard metadata?.isCompanion == true, let outer = innerClassMetadata[info.name]?.outerName.flatMap({ classes[$0] }),
                  kotlinCompanion(of: outer)?.name == info.name else { return false }
            return outer.fields.contains {
                $0.name == name && $0.descriptor == getter.result.descriptor && $0.isStatic
                    && $0.isPublic && !$0.isFinal && $0.constantValue == nil
            }
        }
        for (name, property) in exposedKotlinProperties.sorted(by: { $0.key < $1.key }) {
            let getter = property.getter
            if property.hiddenSetter != nil {
                source += "@set:Deprecated(\"\", level = DeprecationLevel.HIDDEN) "
            }
            let overridesMapView = info.kotlinReadOnlyCollectionSupertypes["java/util/Map"] != nil
                && ["keys", "values", "entries"].contains(name)
            if getter.isProtected && !info.isInterface { source += "protected " }
            if !getter.isStatic, overridesMapView || inheritedKotlinGetters.contains(memberKey(getter))
                || overridesParent(getter, in: info) {
                source += getter.isFinal ? "final override " : "override "
            } else if !info.isInterface && !getter.isFinal {
                source += "open "
            }
            let annotations = JVMFrameworkClasspathExposureRules.propertySourceAnnotation(getter, role: .nominalMember)
            let isMutable = property.isVar && (property.setter != nil || property.hiddenSetter != nil)
                || isMutableField(name, getter: getter)
            source += (isMutable ? "var" : "val") + " `\(name)`: \(kotlinKeywordEscapedType(property.sourceType))"
            if !info.isInterface || annotations != nil
                || hasLegacyDefaultGetter(for: name, getter: getter, in: info, properties: kotlinProperties) {
                source += "\(annotations ?? "") get() = null!!"
                if isMutable {
                    let setter = property.setter ?? property.hiddenSetter
                    source += setter?.isProtected == true ? " protected set(value) {}" : " set(value) {}"
                }
            }
            source += "\n"
        }
        for (field, type) in instanceFields {
            let fieldProperty = info.kotlinFieldProperties[field.name]
            let isMutable = fieldProperty?.isVar ?? !field.isFinal
            let fieldType: String
            if let sourceType = fieldProperty?.sourceType {
                fieldType = kotlinKeywordEscapedType(sourceType)
            } else {
                fieldType = javaInstanceFieldSourceType(field, in: info, erased: type)
            }
            let setter = isMutable ? " set(value) {}" : ""
            let overrides = own.contains {
                !$0.isStatic && $0.parameters.isEmpty && $0.result.descriptor == field.descriptor
                    && propertyShape($0)?.name == field.name && overridesParent($0, in: info)
            }
            source += (field.isProtected ? "protected " : "") + (overrides ? "override " : "")
                + (isMutable ? "var" : "val")
                + " `\(field.name)`: \(fieldType) get() = null!!" + setter + "\n"
        }
        // Concrete classes must implement every abstract property the
        // transitive interfaces declare; classfiles occasionally omit the
        // accessor (android.jar java.time), so emit a stub override.
        if !info.isInterface, info.flags & 0x0400 == 0, !requiredProps.isEmpty {
            var implemented = Set<String>()
            func collect(_ methods: [JVMForeignMethod]) {
                for method in methods where !method.isConstructor && !method.isStatic
                    && method.parameters.isEmpty && expose(method.result) {
                    if let shape = propertyShape(method) { implemented.insert(shape.name) }
                }
            }
            collect(own)
            var visitedSup: Set<String> = [info.name]
            var nextSup = info.superclass
            while let supName = nextSup, visitedSup.insert(supName).inserted,
                  let sup = classes[supName] {
                collect(sup.methods)
                nextSup = sup.superclass
            }
            for name in requiredProps.keys.sorted() where !implemented.contains(name) {
                let requirement = requiredProps[name]!
                source += "override " + (requirement.isVar ? "var" : "val")
                    + " `\(name)`: \(requirement.type) get() = null!!"
                if requirement.isVar { source += " set(value) {}" }
                source += "\n"
            }
        }
        if charSequenceBridged, !own.contains(where: { isCharSequenceGet($0) && !$0.isStatic }),
           let charAt = own.first(where: {
               $0.name == "charAt" && $0.parameters.count == 1 && !$0.isStatic
           }) {
            source += "override operator fun `get`(" + parameters(charAt) + "): "
                + kotlinType(charAt.result) + " = `charAt`(p0)\n"
        }
        if charSequenceBridged {
            let hasLengthProperty = own.contains {
                ($0.name == "getLength" || $0.name == "isLength")
                    && $0.parameters.isEmpty && !$0.isStatic
            }
            if !hasLengthProperty, own.contains(where: {
                $0.name == "length" && $0.parameters.isEmpty && !$0.isStatic && kotlinType($0.result) == "kotlin.Int"
            }) {
                source += "override val `length`: kotlin.Int get() = `length`()\n"
            }
        }
        if numberBridged {
            // kotlin.Number spells Java's *Value methods as to*(); each
            // Kotlin member delegates to its erased classfile counterpart.
            let bridges: [(String, String, String)] = [
                ("toByte", "byteValue", "kotlin.Byte"),
                ("toShort", "shortValue", "kotlin.Short"),
                ("toInt", "intValue", "kotlin.Int"),
                ("toLong", "longValue", "kotlin.Long"),
                ("toFloat", "floatValue", "kotlin.Float"),
                ("toDouble", "doubleValue", "kotlin.Double"),
            ]
            for (toName, javaName, returnType) in bridges {
                let hasJavaMethod = own.contains {
                    $0.name == javaName && $0.parameters.isEmpty && !$0.isStatic
                }
                source += "override fun `\(toName)`(): \(returnType) = "
                    + (hasJavaMethod ? "`\(javaName)`()" : "null!!") + "\n"
            }
        }
        let constantFields = info.fields.compactMap { constantFieldDeclaration($0, sourceName: $0.name) }
        let runtimeFields = info.fields.compactMap { field -> String? in
            guard let type = runtimeStaticFieldType(field, in: info) else { return nil }
            let keyword = field.isFinal ? "val" : "var"
            let setter = field.isFinal ? "" : " set(value) {}"
            let accessor = genericFieldAccessor(field, in: info, type: type)
            let sourceType = javaGenericTypes(accessor)?.result ?? kotlinType(type)
            return "\(keyword) `\(field.name)`: \(sourceType) get() = null!!\(setter)\n"
        }
        func appendKotlinStaticProperties() {
            for (name, property) in info.kotlinStaticProperties.sorted(by: { $0.key < $1.key })
                where isExposed(property.getter) {
                let type = kotlinType(property.getter.result) + (property.isNullable ? "?" : "")
                source += "val `\(name)`: \(type) get() = null!!\n"
            }
        }
        if !allowsCompanion, info.isKotlinObject {
            for declaration in constantFields { source += declaration }
        }
        if allowsCompanion, !projectsKotlinObject, metadata?.companion == nil, companion != nil || !statics.isEmpty || !constantFields.isEmpty || !runtimeFields.isEmpty {
            source += "companion object"
            if let name = staticCompanionObjectName(for: info) { source += " \(name)" }
            if let companion {
                var parents: [String] = []
                if let base = companion.superclass, base != "java/lang/Object", classes[base] != nil,
                   let superclass = superclassReference(base, child: companion) {
                    parents.append(superclass)
                }
                parents += companion.interfaces.filter { classes[$0] != nil }.compactMap {
                    supertypeReference($0, child: companion)
                }
                parents = uniqueSupertypes(parents)
                if !parents.isEmpty { source += " : " + parents.joined(separator: ", ") }
            }
            source += " {\n"
            for declaration in constantFields { source += declaration }
            for declaration in runtimeFields { source += declaration }
            appendKotlinStaticProperties()
            for method in statics {
                if let companion, let instance = companion.methods.first(where: {
                    !$0.isStatic && $0.name == method.name && $0.descriptor == method.descriptor
                }), isDefaultOverload(instance, in: companion) { continue }
                // @JvmStatic bridges do not carry the Kotlin companion's metadata.
                let declaration = companion.flatMap { companion in
                    companion.methods.first {
                        !$0.isStatic && $0.name == method.name && $0.descriptor == method.descriptor
                            && $0.kotlinFunction != nil && !overridesParent($0, in: companion)
                    }
                } ?? method
                let defaults = companion.flatMap { defaultArgumentMethod(for: declaration, in: $0) }
                    ?? defaultArgumentMethod(for: method, in: info)
                source += "external " + functionDeclaration(declaration, acceptsDefaults: defaults != nil) + "\n"
            }
            if let companion {
                for (name, property) in companion.kotlinMemberProperties.sorted(by: { $0.key < $1.key })
                    where exposeSuspendType(property.getter.result) && info.kotlinStaticProperties[name] == nil {
                    source += "val `\(name)`: \(kotlinKeywordEscapedType(property.sourceType)) get() = null!!\n"
                }
                for method in companion.methods where !method.isStatic && !method.isConstructor && isExposed(method) {
                    if isDefaultOverload(method, in: companion) { continue }
                    if statics.contains(where: { $0.name == method.name && $0.descriptor == method.descriptor })
                        && !overridesParent(method, in: companion) { continue }
                    if companion.kotlinMemberProperties.values.contains(where: {
                        $0.getter.name == method.name && $0.getter.descriptor == method.descriptor
                    }) { continue }
                    if overridesParent(method, in: companion)
                        || ["toString()Ljava/lang/String;", "hashCode()I", "equals(Ljava/lang/Object;)Z"].contains(method.name + method.descriptor) {
                        source += "override "
                    }
                    source += "external " + functionDeclaration(
                        method, acceptsDefaults: defaultArgumentMethod(for: method, in: companion) != nil
                    ) + "\n"
                }
                source += nestedClassDeclarations(of: companion.name)
            }
            if let companion {
                for (name, property) in companion.kotlinMemberProperties.sorted(by: { $0.key < $1.key })
                    where exposeSuspendType(property.getter.result) && info.kotlinStaticProperties[name] == nil {
                    source += "val `\(name)`: \(kotlinKeywordEscapedType(property.sourceType)) get() = null!!\n"
                }
                for method in companion.methods where !method.isStatic && !method.isConstructor && isExposed(method) {
                    if statics.contains(where: { $0.name == method.name && $0.descriptor == method.descriptor })
                        && !overridesParent(method, in: companion) { continue }
                    if companion.kotlinMemberProperties.values.contains(where: {
                        $0.getter.name == method.name && $0.getter.descriptor == method.descriptor
                    }) { continue }
                    if overridesParent(method, in: companion)
                        || ["toString()Ljava/lang/String;", "hashCode()I", "equals(Ljava/lang/Object;)Z"].contains(method.name + method.descriptor) {
                        source += "override "
                    }
                    source += "external " + functionDeclaration(method) + "\n"
                }
                source += nestedClassDeclarations(of: companion.name)
            }
            source += "}\n"
        }
        if projectsKotlinObject {
            for declaration in constantFields { source += declaration }
            for declaration in runtimeFields { source += declaration }
            appendKotlinStaticProperties()
            for method in statics {
                source += "external " + functionDeclaration(method) + "\n"
            }
        }
        return (source, supplementalMethod)
    }

    private func constantFieldDeclaration(_ field: JVMForeignField, sourceName: String) -> String? {
        guard field.isStatic, field.isFinal, field.isPublic,
              let constant = field.constantValue, JVMPortableIdentifier.accepts(sourceName),
              let type = try? JVMDescriptor.parse("()" + field.descriptor).1,
              expose(type) else { return nil }
        let kotlin = kotlinType(type)
        let literal: String
        switch (constant, kotlin) {
        case (.int(let v), "kotlin.Boolean"): literal = v != 0 ? "true" : "false"
        case (.int(let v), "kotlin.Char"): literal = String(format: "'\\u%04X'", UInt32(bitPattern: v))
        case (.int(let v), let t) where ["kotlin.Byte", "kotlin.Short", "kotlin.Int"].contains(t):
            literal = String(v)
        case (.long(let v), "kotlin.Long"):
            // The magnitude of Int64.min cannot be parsed as a signed literal.
            literal = v == Int64.min ? "kotlin.Long.MIN_VALUE" : String(v)
        case (.float(let v), "kotlin.Float") where v.isFinite:
            literal = "\(v)f"
        case (.double(let v), "kotlin.Double") where v.isFinite:
            literal = "\(v)"
        case (.string(let s), "kotlin.String"):
            var escaped = "\""
            for scalar in s.unicodeScalars {
                switch scalar {
                case "\\": escaped += "\\\\"
                case "\"": escaped += "\\\""
                case "\n": escaped += "\\n"
                case "\r": escaped += "\\r"
                case "\t": escaped += "\\t"
                case "$": escaped += "\\$"
                default: escaped.unicodeScalars.append(scalar)
                }
            }
            literal = escaped + "\""
        default: return nil
        }
        return "const val `\(sourceName)`: \(kotlin) = \(literal)\n"
    }

    private func runtimeStaticFieldType(_ field: JVMForeignField, in info: JVMClassInfo) -> JVMValueType? {
        guard info.isRuntimeStaticField(field), JVMPortableIdentifier.accepts(field.name),
              field.descriptor != "L\(info.name)$\(field.name);",
              let type = try? JVMDescriptor.parse("()" + field.descriptor).1,
              expose(type) || field.isFinal && type.referenceName.map(Self.jdkToKotlinTypeNames.keys.contains) == true
        else { return nil }
        return type
    }

    // MARK: - Lazy classpath injection

    /// Packages Kotlin auto-imports on the JVM. Lazy classpath entries can
    /// live in any package, but unqualified lookup only needs these; explicit
    /// imports, star imports, and same-package references are matched separately.
    private static let autoImportedPackages: Set<String> = [
        "java.lang", "kotlin.jvm",
    ]

    private static let classMap = LeanJVMJavaToKotlinClassMap.shared
    private static let jdkToKotlinTypeNames = classMap.mappedTypes

    /// java.* classpath entries that the frontend already provides through
    /// synthetic HeaderHelpers declarations rather than bundled sources, so
    /// `nominalNames` cannot see them. Injecting stubs for these would
    /// redeclare the same nominal and fail semantic analysis.
    private static let syntheticJavaNames: Set<String> = [
        // java.io stream/file surface synthesized for kotlin.io interop
        // (HeaderHelpers+SyntheticJavaIOStreamStubs).
        "java/io/Closeable", "java/io/File",
        "java/io/BufferedReader", "java/io/BufferedWriter",
        "java/io/Writer",
        // java.lang compatibility anchors.
        // ClassLoader is now imported from JDK metadata.
        // java.util anchor from the String/Char stub registrations.
        "java/util/Locale",
        // java.util.concurrent.atomic scalar/reference/array family
        // (HeaderHelpers+SyntheticAtomicResidualRegistry).
        "java/util/concurrent/atomic/AtomicInteger",
        "java/util/concurrent/atomic/AtomicLong",
        "java/util/concurrent/atomic/AtomicBoolean",
        "java/util/concurrent/atomic/AtomicReference",
        "java/util/concurrent/atomic/AtomicReferenceArray",
        "java/util/concurrent/atomic/AtomicIntegerArray",
        "java/util/concurrent/atomic/AtomicLongArray",
        // java.lang names that would shadow Kotlin declarations through the
        // java.lang auto-import or same-package resolution. Other java.lang
        // classes (CharSequence, Comparable, exceptions, ...) are still
        // injected: stubs need them as resolvable supertypes, and Kotlin's
        // own declarations win unqualified lookups.
        "java/lang/Boolean", "java/lang/Byte", "java/lang/Short",
        "java/lang/Integer", "java/lang/Long", "java/lang/Float",
        "java/lang/Double", "java/lang/Void", "java/lang/Number",
        "java/lang/StringBuilder", "java/lang/Appendable",
        "java/lang/Deprecated",
    ]

    private static let boxedJavaPrimitives: Set<String> = [
        "java/lang/Boolean", "java/lang/Byte", "java/lang/Character", "java/lang/Short",
        "java/lang/Integer", "java/lang/Long", "java/lang/Float", "java/lang/Double",
    ]

    private static let identifierPattern = try! NSRegularExpression(pattern: #"[A-Za-z_][A-Za-z0-9_]*"#)
    // Kotlin identifiers may be backtick-escaped (mandatory for keyword
    // segments such as `annotation` in `javax.`annotation`.processing.Generated`).
    // The lazy-class scan must see through the escapes or it misses the
    // reference and never injects the class (KSP/Room generated sources).
    private static let pathSegmentPattern = "(?:[A-Za-z_][A-Za-z0-9_]*|`[^`\\n]+`)"
    private static let dottedPathPattern = pathSegmentPattern + "(?:\\." + pathSegmentPattern + ")+"
    private static let importPathPattern = pathSegmentPattern + "(?:\\." + pathSegmentPattern + ")*"
    private static let dottedPattern = try! NSRegularExpression(pattern: dottedPathPattern)
    private static let explicitImportPattern = try! NSRegularExpression(pattern: "(?m)^\\s*import\\s+(" + importPathPattern + ")(?:\\s+as\\s+" + pathSegmentPattern + ")?\\s*(?://.*)?$")
    private static let starImportPattern = try! NSRegularExpression(pattern: "import\\s+(" + importPathPattern + ")\\.\\*")
    private static let packagePattern = try! NSRegularExpression(pattern: "^\\s*package\\s+(" + importPathPattern + ")", options: [.anchorsMatchLines])

    /// Computes the set of lazy classpath classes that must be injected:
    /// classes named by user sources (imports, qualified references,
    /// star/auto/same-package lookups) and fully-qualified references in
    /// injected JVM stdlib sources, plus the transitive closure over
    /// supertypes and emitted method signature types.
    private func referencedLazyClasses(
        into ctx: CompilationContext, covered: Set<String>, additionalRoots: Set<String>,
        preparedInheritance: inout Set<String>
    ) -> Set<String> {
        // normalized dotted name -> binary class names ("a.b.C.D" may come
        // from either a/b/C$D or a/b/C/D, so keep every candidate).
        var normalizedToBinary: [String: [String]] = [:]
        var lazyTopLevelByPackage: [String: [(short: String, name: String)]] = [:]
        var lazyTopLevelFunctionsByPackage: [String: [(member: String, name: String)]] = [:]
        var facadesByCallable: [String: [String]] = [:]
        var lazyCallablesByPackage: [String: [(short: String, name: String)]] = [:]
        for name in lazyClassNames {
            let parts = name.split(separator: "/").map(String.init)
            let normalized = parts.joined(separator: ".").replacingOccurrences(of: "$", with: ".")
            normalizedToBinary[normalized, default: []].append(name)
            guard parts.count >= 2 else { continue }
            let package = parts.dropLast().joined(separator: ".")
            let short = parts.last!
            if !name.contains("$") {
                lazyTopLevelByPackage[package, default: []].append((short, name))
                if let info = classes[name], info.isKotlinFileFacade == true {
                    for method in info.methods where method.isStatic && isExposed(method) {
                        lazyTopLevelFunctionsByPackage[package, default: []].append((method.sourceName, name))
                    }
                    if let metadata = kotlinMetadata(info), metadata.isPackage {
                        for alias in metadata.typeAliases where alias.isPublic {
                            lazyTopLevelByPackage[package, default: []].append((alias.name, name))
                        }
                    }
                }
            }
            // Imports name Kotlin callables by package, not their JVM facade.
            if let info = classes[name], info.isKotlinFileFacade == true, !isCovered(name, covered: covered) {
                let functions = Set(info.methods.filter { $0.isStatic && isExposed($0) }.map(\.sourceName)
                    + info.kotlinTopLevelProperties.map { $0.source.name } + info.kotlinTopLevelConstants.values)
                for function in functions {
                    facadesByCallable[package + "." + function, default: []].append(name)
                    lazyCallablesByPackage[package, default: []].append((function, name))
                }
            }
        }

        var matched = Set<String>()
        func matchTokenPrefixes(_ token: String, includeCallables: Bool = false) {
            let unescaped = token.replacingOccurrences(of: "`", with: "")
            let parts = unescaped.split(separator: ".").map(String.init)
            // Segments that are only escapes (e.g. "`.`" inside a string
            // literal) strip down to separators, leaving no parts at all.
            guard !parts.isEmpty else { return }
            for end in 1...parts.count {
                let prefix = parts.prefix(end).joined(separator: ".")
                if let binaries = normalizedToBinary[prefix] { matched.formUnion(binaries) }
                if includeCallables, let facades = facadesByCallable[prefix] { matched.formUnion(facades) }
            }
        }
        func identifierMatches(_ filePackage: String?, identifiers: Set<String>, packages: Set<String>) {
            var lookupPackages = packages
            if let filePackage { lookupPackages.insert(filePackage) }
            for package in lookupPackages {
                for entry in lazyTopLevelByPackage[package] ?? [] where identifiers.contains(entry.short) {
                    matched.insert(entry.name)
                }
                for entry in lazyCallablesByPackage[package] ?? [] where identifiers.contains(entry.short) {
                    matched.insert(entry.name)
                }
                for entry in lazyTopLevelFunctionsByPackage[package] ?? [] where identifiers.contains(entry.member) {
                    matched.insert(entry.name)
                }
            }
        }

        for file in ctx.sourceManager.fileIDs() {
            let origin = ctx.sourceManager.origin(of: file)
            guard origin == .residualStdlib || origin == .user else { continue }
            let text = String(decoding: ctx.sourceManager.contents(of: file), as: UTF8.self)
            let range = NSRange(text.startIndex..., in: text)
            if origin == .residualStdlib {
                // Bundled JVM declarations reference JDK types by FQN; the
                // identifier/same-package heuristics would mistake stdlib
                // declarations for classpath references.
                for match in Self.dottedPattern.matches(in: text, range: range) {
                    if let r = Range(match.range, in: text) { matchTokenPrefixes(String(text[r])) }
                }
                // Projected Compose declarations can name a scope that the app
                // only uses as an implicit lambda receiver, so scan their
                // identifiers as well as fully qualified signature types.
                if !pluginBindings.containsProjectedSource(file) { continue }
            }
            var identifiers = Set<String>()
            for match in Self.identifierPattern.matches(in: text, range: range) {
                if let r = Range(match.range, in: text) { identifiers.insert(String(text[r])) }
            }
            var filePackage: String?
            if let match = Self.packagePattern.firstMatch(in: text, range: range),
               let r = Range(match.range(at: 1), in: text) {
                filePackage = String(text[r]).replacingOccurrences(of: "`", with: "")
            }
            var starPackages = Self.autoImportedPackages
            for match in Self.starImportPattern.matches(in: text, range: range) {
                if let r = Range(match.range(at: 1), in: text) {
                    starPackages.insert(String(text[r]).replacingOccurrences(of: "`", with: ""))
                }
            }
            for match in Self.dottedPattern.matches(in: text, range: range) {
                if let r = Range(match.range, in: text) { matchTokenPrefixes(String(text[r]), includeCallables: true) }
            }
            for match in Self.explicitImportPattern.matches(in: text, range: range) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let parts = String(text[range]).replacingOccurrences(of: "`", with: "").split(separator: ".").map(String.init)
                guard parts.count > 1 else { continue }
                let package = parts.dropLast().joined(separator: ".")
                let member = parts.last!
                for entry in lazyTopLevelFunctionsByPackage[package] ?? [] where entry.member == member {
                    matched.insert(entry.name)
                }
                for entry in lazyTopLevelByPackage[package] ?? [] where entry.short == member {
                    matched.insert(entry.name)
                }
            }
            identifierMatches(filePackage, identifiers: identifiers, packages: starPackages)
        }

        // Map every matched name (inner classes included) to its top-level
        // owner; only top-level classes are emitted by inject(into:).
        var needed = Set<String>()
        var queue: [String] = []
        func isInjected(_ name: String) -> Bool {
            guard let info = classes[name] else { return false }
            return !isCovered(info.name, covered: covered)
        }
        func markNeeded(_ name: String) {
            var top = name
            while let outer = innerClassMetadata[top]?.outerName { top = outer }
            if lazyClassNames.contains(top), isInjected(top), needed.insert(top).inserted { queue.append(top) }
        }
        for name in matched.union(additionalRoots) { markNeeded(name) }
        func signatureNames(_ type: JVMValueType) -> [String] {
            guard let name = type.referenceName else { return [] }
            var n = name
            while n.hasPrefix("[") { n.removeFirst() }
            if n.hasPrefix("L"), n.hasSuffix(";") { n = String(n.dropFirst().dropLast()) }
            guard !["Z", "B", "C", "S", "I", "J", "F", "D"].contains(n), !n.isEmpty else { return [] }
            return [n]
        }
        var edgeProcessed = Set<String>()
        func processEdges(_ name: String, prepareInheritance: Bool) {
            guard let initial = classes[name] else { return }
            let needsPreparation = prepareInheritance && preparedInheritance.insert(name).inserted
            guard edgeProcessed.insert(name).inserted || needsPreparation else { return }
            // Keep the existing opaque/annotation traversal policy. But a
            // selected lazy class's inherited members may add signature types
            // not present in its own classfile, including ones inherited from
            // hidden or source-covered ancestors. Materialize those members
            // before following the exact emitted signature dependencies.
            let skipsEdges = initial.isAnnotation && initial.methods.allSatisfy(\.isStatic)
                || JVMFrameworkClasspathExposureRules.nominalProjection(initial, in: self)?.isOpaqueInterface == true
            if needsPreparation { importInheritedMembers(for: [name]) }
            guard !skipsEdges, let info = classes[name] else { return }
            for parent in [info.superclass].compactMap({ $0 }) + info.interfaces {
                // Covered supertypes render as Kotlin/platform names and need
                // no stub; every other lazy supertype joins the closure.
                if lazyClassNames.contains(parent), isInjected(parent) {
                    markNeeded(parent)
                }
            }
            // Sealed subclasses can live outside the owner's inline nest, but
            // exhaustiveness still needs every direct subclass in the module.
            for child in info.kotlinSealedSubclasses
            where lazyClassNames.contains(child) && isInjected(child) {
                markNeeded(child)
            }
            func markSourceTypes(_ types: [String]) {
                for type in types {
                    let range = NSRange(type.startIndex..., in: type)
                    for match in Self.dottedPattern.matches(in: type, range: range) {
                        guard let token = Range(match.range, in: type) else { continue }
                        for name in normalizedToBinary[String(type[token])] ?? [] { markNeeded(name) }
                    }
                }
            }
            for (property, _) in info.kotlinTopLevelProperties {
                markSourceTypes([property.result] + [property.receiver].compactMap { $0 }
                    + property.typeParameters.flatMap(\.bounds))
            }
            if let metadata = kotlinMetadata(info) {
                for alias in metadata.typeAliases where alias.isPublic || alias.isProtected {
                    if let type = typeAliasExpandedSource(alias, metadata: metadata) {
                        markSourceTypes([type.source.replacingOccurrences(of: "`", with: "")])
                    }
                }
            }
            markSourceTypes(info.kotlinMemberProperties.values.map(\.sourceType))
            markSourceTypes(info.kotlinFieldProperties.values.compactMap(\.sourceType))
            markSourceTypes(info.kotlinParameterizedSupertypes.values.flatMap { $0 })
            markSourceTypes(info.methods.compactMap(\.kotlinConstructorParameterSourceTypes).flatMap { $0 })
            // Covered Kotlin supertypes render from kotlinSupertypes; their
            // type arguments can name lazy classpath classes that no other
            // signature references.
            markSourceTypes(Array(info.kotlinSupertypes.values))
            if info.isAnnotation {
                func markDefault(_ value: JVMAnnotationValue) {
                    switch value {
                    case let .classType(descriptor):
                        for name in signatureNames(.reference(descriptor, nullable: false)) where lazyClassNames.contains(name) && isInjected(name) {
                            markNeeded(name)
                        }
                    case let .annotation(annotation):
                        for (_, nested) in annotation.values { markDefault(nested) }
                    case let .array(elements):
                        for element in elements { markDefault(element) }
                    default:
                        break
                    }
                }
                for method in info.methods { if let value = method.annotationDefault { markDefault(value) } }
            }
            if let signature = info.genericSignature {
                for supertype in javaSignatureSupertypes(signature) {
                    for reference in supertype.referencedClasses
                    where lazyClassNames.contains(reference) && isInjected(reference) {
                        markNeeded(reference)
                    }
                }
            }
            for name in classTypeParameterBounds(info).referencedClasses { markNeeded(name) }
            for name in info.genericSupertypeSignatures.keys {
                if let supertype = javaGenericSupertype(name, of: info) {
                    for reference in supertype.referencedClasses { markNeeded(reference) }
                }
            }
            for (constructor, _, _) in info.kotlinLoweredConstructors {
                markSourceTypes(constructor.parameters.map(\.sourceType))
            }
            for (constructor, _) in info.kotlinValueClassConstructors {
                markSourceTypes(constructor.parameters.map(\.sourceType))
            }
            for method in info.methods where isExposed(method) {
                if let types = javaGenericTypes(method) { for name in types.referencedClasses { markNeeded(name) } }
                for type in method.sourceParameters + [method.sourceResult] {
                    for ref in signatureNames(type)
                    where lazyClassNames.contains(ref) && isInjected(ref) {
                        markNeeded(ref)
                    }
                }
                // Kotlin metadata can name types erased from the descriptor,
                // such as a parameter of a Compose receiver lambda.
                if let function = method.kotlinFunction {
                    let sourceTypes = (function.contextParameters + function.parameters).map(\.sourceType)
                        + [function.result] + [function.receiver].compactMap { $0 }
                        // Type-parameter bounds (rendered in `where` clauses)
                        // can name classes absent from the erased signature.
                        + function.typeParameters.flatMap(\.bounds)
                    markSourceTypes(sourceTypes)
                }
                if let function = method.kotlinSuspendFunction {
                    markSourceTypes(function.parameters.compactMap(\.sourceType) + [function.sourceResult].compactMap { $0 }
                        + function.typeParameters.flatMap(\.bounds))
                }
                // Regular member functions keep their Kotlin signature types
                // only in the class's @Metadata; emitted stubs render those
                // source types (e.g. `Class<out T>` arguments erased from the
                // JVM descriptor), so the closure must follow them as well.
                if method.kotlinSuspendFunction == nil, let function = kotlinFunction(method) {
                    var names = Set<String>()
                    for parameter in function.parameters {
                        Self.kotlinMetadataClassNames(parameter.varargType ?? parameter.type, into: &names)
                    }
                    Self.kotlinMetadataClassNames(function.result, into: &names)
                    if let receiver = function.receiver {
                        Self.kotlinMetadataClassNames(receiver, into: &names)
                    }
                    for parameter in function.typeParameters {
                        for bound in parameter.bounds {
                            Self.kotlinMetadataClassNames(bound, into: &names)
                        }
                    }
                    for name in names { markNeeded(name) }
                }
            }
            for field in info.fields
            where (field.isStatic || info.isRuntimeInstanceField(field))
                && (field.isPublic || field.isProtected) && field.access & 0x1000 == 0 {
                if field.isEnumEntry {
                    for marker in enumEntryOptInAnnotations(field) {
                        // Field metadata may name a marker in a different lazy
                        // package, even if no consuming source mentions it.
                        markNeeded(String(marker.descriptor.dropFirst().dropLast()))
                    }
                }
                guard let type = try? JVMDescriptor.parse("()" + field.descriptor).1,
                      expose(type)
                else { continue }
                for ref in signatureNames(type)
                where lazyClassNames.contains(ref) && isInjected(ref) {
                    markNeeded(ref)
                }
                if field.genericSignature != nil {
                    let accessor = genericFieldAccessor(field, in: info, type: type)
                    for name in javaGenericTypes(accessor)?.referencedClasses ?? [] { markNeeded(name) }
                }
            }
            // Nested classes are emitted inside their owner's stub but are
            // not worklist items themselves; their signature types still
            // need to join the closure.
            for entry in innerClassesByOwner[name] ?? [] {
                if classes[entry.name] != nil { processEdges(entry.name, prepareInheritance: prepareInheritance) }
            }
        }
        // Every eagerly injected class can reference lazy types in its own
        // emitted signatures, so their edges seed the closure as well. Eager
        // inheritance was materialized by load; lazy worklist entries were not.
        for name in classes.keys where !lazyClassNames.contains(name) && isInjected(name) {
            processEdges(name, prepareInheritance: false)
        }
        while let name = queue.popLast() { processEdges(name, prepareInheritance: true) }
        return needed
    }

    /// Whether a classpath parent renders as a Kotlin declaration rather
    /// than an injected stub, i.e. `kotlinSupertypeName` maps it onto a
    /// provided kotlin.* nominal. Such parents' members cannot be matched
    /// against erased classfile signatures for `override` purposes.
    private func resolvesToKotlinDecl(_ name: String) -> Bool {
        activeCoveredNames.contains(name) && Self.jdkToKotlinTypeNames[name] != nil
    }

    private lazy var javaAncestry = JavaAncestry(hierarchyClasses)

    struct JavaAncestry {
        struct Contracts: OptionSet {
            let rawValue: UInt64
            static let number = Contracts(rawValue: 1)
            static let charSequence = Contracts(rawValue: 2)
            static let appendable = Contracts(rawValue: 4)
            static let iterable = Contracts(rawValue: 8)
        }

        private let inclusive: [String: Contracts]

        init(_ hierarchy: [String: JVMClassInfo]) {
            var ids: [String: UInt64] = [
                "java/lang/Number": 0, "java/lang/CharSequence": 1,
                "java/lang/Appendable": 2, "java/lang/Iterable": 3,
            ]
            ids.reserveCapacity(hierarchy.count + 4)
            for name in hierarchy.keys where ids[name] == nil {
                ids[name] = UInt64(ids.count)
            }
            var edges: [UInt64] = []
            edges.reserveCapacity(hierarchy.count * 2)
            for (name, info) in hierarchy {
                guard let child = ids[name] else { continue }
                if let superclass = info.superclass, let parent = ids[superclass] {
                    edges.append(parent)
                    edges.append(child)
                }
                for interface in info.interfaces {
                    guard let parent = ids[interface] else { continue }
                    edges.append(parent)
                    edges.append(child)
                }
            }
            let input = JVMJavaAncestryInput(edges: edges, nodeCount: UInt64(ids.count))
            let masks = requireLeanResult(LeanParser.runScan(input, capacityBoost: max(0, ids.count - edges.count))).masks
            precondition(masks.count == ids.count)
            inclusive = ids.compactMapValues { id in
                let mask = masks[Int(id)]
                return mask == 0 ? nil : Contracts(rawValue: mask)
            }
        }

        // Imported classes can have rewritten direct parents. Only subsequent
        // hops follow the original classfile hierarchy.
        func parents(of info: JVMClassInfo) -> Contracts {
            var contracts = info.superclass.flatMap { inclusive[$0] } ?? []
            for name in info.interfaces {
                if let other = inclusive[name] { contracts.formUnion(other) }
            }
            return contracts
        }
    }

    private func defaultArgumentMethod(for method: JVMForeignMethod, in info: JVMClassInfo) -> JVMForeignMethod? {
        // Instance/interface/companion suspend helpers have additional
        // dispatch ownership rules; only imported file facades opt in here.
        if method.kotlinFunction?.isSuspend == true {
            guard method.kotlinSuspendFunction != nil, method.isStatic,
                  method.kotlinComposeABI == nil, info.isKotlinFileFacade == true else { return nil }
        }
        if let direct = LeanJVMClasspathDefault.select(for: method, owner: info.name, candidates: info.defaultArgumentMethods) {
            return direct
        }
        guard info.name == method.owner, info.isInterface,
              let function = ordinaryInterfaceDefaultFunction(for: method)
        else { return nil }

        func select(in candidates: [JVMForeignMethod]) -> (method: JVMForeignMethod?, ambiguous: Bool) {
            guard let selected = LeanJVMClasspathDefault.select(for: method, function: function, candidates: candidates) else {
                return (nil, false)
            }
            let count = candidates.filter {
                $0.isStatic && $0.name == selected.name && $0.descriptor == selected.descriptor
            }.count
            return count == 1 ? (selected, false) : (nil, true)
        }

        return physicalInterfaceDefaultMethod(for: method, in: info, select: select)
    }

    /// Suspend calls retain their logical reference and let coroutine lowering
    /// insert the continuation. Resolve only the physical helper host here;
    /// never install this helper in importedDefaultMethods.
    func physicalSuspendInterfaceDefaultMethod(
        for symbol: SymbolID, name: String, descriptor: String
    ) -> JVMForeignMethod? {
        guard let logical = method(for: symbol), logical.isSuspend, logical.isInterface, !logical.isStatic,
              let owner = hierarchyClasses[logical.owner], owner.isInterface,
              let projectedOwner = classes[logical.owner], projectedOwner.isInterface
        else { return nil }
        let physicalDescriptor = logical.suspendABI.descriptor
        func matches(_ candidate: JVMForeignMethod) -> Bool {
            candidate.owner == logical.owner && candidate.name == logical.name
                && candidate.descriptor == physicalDescriptor && !candidate.isStatic
        }
        let rawMethods = owner.methods.filter(matches)
        let projectedMethods = projectedOwner.methods.filter(matches)
        guard rawMethods.count == 1, projectedMethods.count == 1,
              let raw = projectedMethods.first,
              ordinaryInterfaceDefaultFunction(for: raw, suspend: true) != nil
        else { return nil }

        func select(in candidates: [JVMForeignMethod]) -> (method: JVMForeignMethod?, ambiguous: Bool) {
            let matches = candidates.filter { $0.isStatic && $0.name == name && $0.descriptor == descriptor }
            return matches.count == 1 ? (matches.first, false) : (nil, matches.count > 1)
        }
        return physicalInterfaceDefaultMethod(for: raw, in: owner, select: select)
    }

    private func physicalInterfaceDefaultMethod(
        for method: JVMForeignMethod, in info: JVMClassInfo,
        select: ([JVMForeignMethod]) -> (method: JVMForeignMethod?, ambiguous: Bool)
    ) -> JVMForeignMethod? {
        // The declaration's own physical helper always takes precedence,
        // including compatibility-mode interfaces with both carriers.
        let direct = select(info.defaultArgumentMethods)
        if let selected = direct.method { return selected }
        guard !direct.ambiguous, let helper = ownedLegacyDefaultHelper(for: method.owner) else { return nil }
        return select(helper.defaultArgumentMethods).method
    }

    private func hasLegacyDefaultGetter(
        for name: String, getter: JVMForeignMethod, in info: JVMClassInfo, properties: [JVMKotlinPropertyInfo]
    ) -> Bool {
        guard getter.owner == info.name, getter.isInterface, getter.isAbstract, !getter.isStatic,
              getter.parameters.isEmpty, !getter.isAccessorlessField,
              let property = info.kotlinMemberProperties[name], !property.isVar,
              property.setter == nil, property.hiddenSetter == nil else { return false }
        let matches = properties.filter { $0.getter == getter.name && $0.getterDescriptor == getter.descriptor }
        guard matches.count == 1, let metadata = matches.first, !metadata.isAbstract, metadata.setter == nil,
              let helper = ownedLegacyDefaultHelper(for: info.name),
              let implementation = helper.legacyInterfaceDefault(for: getter, owner: info.name)
        else { return false }
        return !implementation.isProtected && !implementation.isPackagePrivate
    }

    private func ownedLegacyDefaultHelper(for owner: String) -> JVMClassInfo? {
        // Old Kotlin interface defaults live in an actual synthetic nested
        // class. Its name is the ABI convention, not sufficient authority:
        // require both classfiles' InnerClasses ownership and metadata kind.
        let helperName = owner + "$DefaultImpls"
        guard let entry = innerClassMetadata[helperName], entry.outerName == owner,
              entry.innerName == "DefaultImpls", entry.access & 0x0019 == 0x0019
        else { return nil }
        func recordsHelper(_ info: JVMClassInfo) -> Bool {
            let entries = info.innerClasses.filter { $0.name == helperName }
            guard entries.count == 1, let record = entries.first else { return false }
            return record.outerName == entry.outerName && record.innerName == entry.innerName && record.access == entry.access
        }
        guard let rawOwner = hierarchyClasses[owner], rawOwner.isInterface,
              let helper = hierarchyClasses[helperName], !helper.isInterface,
              helper.flags & 0x0011 == 0x0011, !helper.hasEnclosingMethod,
              recordsHelper(rawOwner), recordsHelper(helper),
              let metadata = helper.annotations.first(where: { $0.descriptor == "Lkotlin/Metadata;" }),
              case .constant(.int(3))? = metadata.values.first(where: { $0.0 == "k" })?.1
        else { return nil }
        return helper
    }

    /// Generic signatures name the declaring class's own type variables
    /// (`Reference.get` -> `()TT;`) while descriptors erase them to the bound
    /// (`java/lang/Object`). Recover the variable so stubs keep `T` instead of
    /// `kotlin.Any`; method-level `<T>` signatures keep the existing
    /// `genericResultParameter` handling and are skipped here.
    private func classTypeVariableSubstitution(
        for method: JVMForeignMethod
    ) -> (parameters: [Int: String], result: String?)? {
        guard method.kotlinSuspendFunction == nil,
              let classParameters = classes[method.owner]?.classTypeParameterNames, !classParameters.isEmpty,
              let parsed = LeanJVMSignatureVariables.decode(method.genericSignature, parameterCount: method.parameters.count)
        else { return nil }
        let valid = Set(classParameters)
        // Substitution is only descriptor-safe for variables erasing to
        // Object: the stub declares type parameters without bounds, so a
        // bounded variable (e.g. `T extends Number`) would erase to Object
        // while the physical parameter keeps the bound's descriptor.
        var parameters: [Int: String] = [:]
        for (index, variable) in parsed.parameters
        where valid.contains(variable) && method.parameters[index].descriptor == "Ljava/lang/Object;" {
            parameters[index] = variable
        }
        let result = parsed.result.flatMap {
            valid.contains($0) && method.result.descriptor == "Ljava/lang/Object;" ? $0 : nil
        }
        return (parameters, result)
    }

    func jdkInterfaceOverrides(
        _ name: String, superclassInterface: String
    ) -> (parent: String, source: String, methods: [JVMForeignMethod]) {
        guard let info = classes[name], info.isInterface, info.interfaces.contains(superclassInterface) else {
            return (superclassInterface, "", [])
        }
        let abstract = info.methods.filter {
            $0.isAbstract && !$0.isStatic && isExposed($0)
                && (javaCollectionResult($0) != nil || !overridesParent($0, in: info))
        }
        let source = abstract.map { "    override external " + functionDeclaration($0) }.joined(separator: "\n")
        return (name, source, abstract)
    }

    private func functionDeclaration(
        _ method: JVMForeignMethod, asExtension: Bool = false, asFacadeMember: Bool = false,
        acceptsDefaults: Bool = false, usesKotlinMetadata: Bool = true, forcedResult: String? = nil
    ) -> String {
        if usesKotlinMetadata, method.kotlinFunction?.hasInlineContextCallback != true,
           method.kotlinFunction?.composableParameters.isEmpty != false,
           method.kotlinFunction?.contextParameters.isEmpty != false,
           let owner = declaringClass(for: method), let function = kotlinFunction(method) {
            return kotlinFunctionDeclaration(function, owner: owner)
        }
        if usesKotlinMetadata, let function = method.kotlinFunction {
            return kotlinFunctionDeclaration(function, asFacadeMember: asFacadeMember, acceptsDefaults: acceptsDefaults)
        }
        let suspend = method.kotlinSuspendFunction
        var receiver = ""
        if asExtension, let type = method.sourceParameters.first {
            receiver = kotlinType(type) + (suspend?.receiverIsNullable == true ? "?." : ".")
        }
        let javaTypes = javaGenericTypes(method)
        let classTypeVariables = classTypeVariableSubstitution(for: method)
        let ownerResult = method.kotlinOwnerResultParameter.map { "`\($0)`" }
        let genericResult = method.genericResultParameter.map { "`\($0.name)`" }
        let javaResult = javaTypes?.result
        let forced = forcedResult
        let classVariableResult = classTypeVariables?.result.map { "`\($0)`" }
        let erasedResult = kotlinType(method.sourceResult) + (suspend != nil && method.sourceResult.isNullable ? "?" : "")
        let result = ownerResult ?? genericResult ?? suspend?.sourceResult.map { kotlinKeywordEscapedType($0) }
            ?? javaResult ?? forced ?? classVariableResult ?? erasedResult
        let javaGeneric = javaTypes.flatMap { types in
            types.typeParameters.isEmpty ? nil
                : "<" + types.typeParameters.map { "`\($0)`" }.joined(separator: ", ") + "> "
        }
        let javaBounds = javaGeneric == nil ? [] : javaTypes?.bounds.map { "`\($0.name)`: \($0.type)" } ?? []
        let generic = javaGeneric ?? method.genericResultParameter.map { parameter -> String in
            let resultType = kotlinType(method.result)
            let bound = resultType == "kotlin.Any" ? "kotlin.Any?" : resultType
            return "<`\(parameter.name)`: \(bound)> "
        } ?? ""
        // Suspend metadata carries the function's own type parameters (e.g.
        // `suspend CoroutineScope.() -> T`); declare them so parameter source
        // types can reference them.
        let suspendTypeParameters = suspend?.typeParameters ?? []
        let suspendGeneric = suspendTypeParameters.isEmpty ? "" : "<"
            + suspendTypeParameters.map { "`\($0.name)`" }.joined(separator: ", ") + "> "
        let suspendBounds = suspendTypeParameters.flatMap { parameter in
            parameter.bounds.map { "`\(parameter.name)`: " + kotlinKeywordEscapedType($0) }
        }
        let allBounds = javaGeneric == nil ? suspendBounds : javaBounds
        let whereClause = allBounds.isEmpty ? "" : " where " + allBounds.joined(separator: ", ")
        let modifier = suspend == nil ? "" : "suspend "
        return modifier + "fun " + (generic.isEmpty ? suspendGeneric : generic) + "\(receiver)`\(method.sourceName)`(" + parameters(method, droppingReceiver: asExtension, javaTypes: javaTypes?.parameters, classTypeVariables: classTypeVariables) + "): " + result + whereClause
    }

    private func kotlinFunctionDeclaration(_ function: JVMKotlinFunction, asFacadeMember: Bool, acceptsDefaults: Bool) -> String {
        // Parenthesize function types so the dot binds to the entire receiver.
        let receiver = asFacadeMember ? "" : function.receiver.map {
            let type = kotlinKeywordEscapedType($0)
            return type.contains("->") ? "(\(type))." : type + "."
        } ?? ""
        let context = function.contextParameters.enumerated().map { index, parameter in
            let name = parameter.name.flatMap { JVMPortableIdentifier.accepts($0) ? $0 : nil } ?? "context\(index)"
            return "`\(name)`: " + kotlinKeywordEscapedType(parameter.sourceType)
        }
        let prefix = asFacadeMember || context.isEmpty ? "" : "context(" + context.joined(separator: ", ") + ") "
        let receiverParameter = asFacadeMember ? context + (function.receiver.map { ["p\(context.count): " + kotlinKeywordEscapedType($0)] } ?? []) : []
        let parameters = receiverParameter + function.parameters.enumerated().map { index, parameter in
            let fallback = "p\(index + receiverParameter.count)"
            let name = receiverParameter.isEmpty ? parameter.name.map { JVMPortableIdentifier.accepts($0) ? "`\($0)`" : fallback } ?? fallback : fallback
            // Sema only needs the presence of a default. The classfile
            // helper evaluates its actual value at the call site.
            let defaultValue = acceptsDefaults && parameter.hasDefaultValue ? " = null!!" : ""
            let inlineModifier = function.hasInlineContextCallback && !asFacadeMember
                ? (parameter.isCrossinline ? "crossinline " : parameter.isNoinline ? "noinline " : "") : ""
            return inlineModifier + (parameter.isVararg ? "vararg " : "") + name + ": " + kotlinKeywordEscapedType(parameter.sourceType) + defaultValue
        }
        let (generics, whereClause) = kotlinTypeParameterSyntax(function.typeParameters)
        let inline = function.hasInlineContextCallback && !asFacadeMember ? "inline " : ""
        let operatorModifier = function.isOperator && !asFacadeMember ? "operator " : ""
        let infix = function.isInfix && !asFacadeMember ? "infix " : ""
        return prefix + inline + operatorModifier + infix + (function.isSuspend ? "suspend " : "") + "fun \(generics)\(receiver)`\(function.name)`("
            + parameters.joined(separator: ", ") + "): " + kotlinKeywordEscapedType(function.result) + whereClause
    }

    private func kotlinFunctionDeclaration(_ function: JVMKotlinFunctionInfo, owner: JVMClassInfo) -> String {
        let typeParameters = (kotlinMetadata(owner)?.typeParameters ?? []) + function.typeParameters
        let names = Dictionary(typeParameters.map { ($0.id, $0.name) }, uniquingKeysWith: { _, name in name })
        let type = { (type: JVMKotlinType) in self.kotlinSourceType(type, parameters: names) }
        let genericParameters = function.typeParameters.map { parameter in
            let bound = parameter.bounds.first.map { ": " + type($0) } ?? ""
            return "`\(parameter.name)`" + bound
        }
        let generics = genericParameters.isEmpty ? "" : "<" + genericParameters.joined(separator: ", ") + "> "
        let parameters = kotlinParameterDeclarations(function.parameters, typeParameters: names)
        let receiver: String
        if let extensionType = function.receiver {
            let receiverType = type(extensionType)
            receiver = (extensionType.isRootFunctionType ? "(\(receiverType))" : receiverType) + "."
        } else { receiver = "" }
        let operatorModifier = function.isOperator ? "operator " : ""
        let infixModifier = function.isInfix ? "infix " : ""
        let suspendModifier = function.isSuspend ? "suspend " : ""
        return operatorModifier + infixModifier + suspendModifier
            + "fun " + generics + receiver + "`\(function.name)`(" + parameters.joined(separator: ", ") + "): " + type(function.result)
    }

    private func kotlinTypeParameterSyntax(
        _ parameters: [JVMKotlinFunction.TypeParameter]
    ) -> (generics: String, whereClause: String) {
        let typeNames = parameters.map { "`\($0.name)`" }
        let generics = typeNames.isEmpty ? "" : "<" + typeNames.joined(separator: ", ") + "> "
        let bounds = parameters.flatMap { parameter in
            parameter.bounds.map { "`\(parameter.name)`: " + kotlinKeywordEscapedType($0) }
        }
        let whereClause = bounds.isEmpty ? "" : " where " + bounds.joined(separator: ", ")
        return (generics, whereClause)
    }

    private func typeAliasExpandedSource(_ alias: JVMKotlinTypeAliasInfo, metadata: JVMKotlinClassMetadata?) -> (source: String, names: [Int: String])? {
        guard let expanded = alias.expandedType ?? alias.underlyingType else { return nil }
        let typeParameters = (metadata?.typeParameters ?? []) + alias.typeParameters
        let names = Dictionary(typeParameters.map { ($0.id, $0.name) }, uniquingKeysWith: { _, name in name })
        return (kotlinSourceType(expanded, parameters: names), names)
    }

    private func typeAliasDeclaration(_ alias: JVMKotlinTypeAliasInfo, metadata: JVMKotlinClassMetadata?) -> String? {
        guard alias.isPublic || (alias.isProtected && metadata?.isPackage == false),
              let expanded = typeAliasExpandedSource(alias, metadata: metadata) else { return nil }
        let parameters = alias.typeParameters.map { parameter in
            let bound = parameter.bounds.first.map { ": " + kotlinSourceType($0, parameters: expanded.names) } ?? ""
            return "`\(parameter.name)`" + bound
        }.joined(separator: ", ")
        let visibility = alias.isProtected && metadata?.isPackage == false ? "protected " : ""
        return visibility + "typealias `\(alias.name)`" + (parameters.isEmpty ? "" : "<\(parameters)>")
            + " = " + expanded.source + "\n"
    }

    private func parameters(_ method: JVMForeignMethod, droppingReceiver: Bool = false, javaTypes: [String]? = nil, classTypeVariables: (parameters: [Int: String], result: String?)? = nil) -> String {
        let suspend = method.kotlinSuspendFunction
        let types = method.sourceParameters.dropFirst(droppingReceiver ? 1 : 0)
        let receiverInParameters = suspend?.receiverIsNullable != nil && !droppingReceiver
        let names = suspend?.parameters.compactMap(\.name) ?? []
        let useNames = names.count == suspend?.parameters.count && names.allSatisfy(JVMPortableIdentifier.accepts)
            && Set(names).count == names.count
        return types.enumerated().map { index, parameter in
            let isVararg = method.isVarargs && index == types.count - 1
            let name: String
            let nullable: Bool
            let suspendSourceType: String?
            if receiverInParameters && index == 0 {
                name = "`$receiver`"
                nullable = suspend?.receiverIsNullable == true
                suspendSourceType = nil
            } else if let suspend {
                let metadataIndex = index - (receiverInParameters ? 1 : 0)
                name = useNames ? "`\(names[metadataIndex])`" : "p\(index)"
                nullable = suspend.parameters[metadataIndex].isNullable
                suspendSourceType = suspend.parameters[metadataIndex].sourceType.map { kotlinKeywordEscapedType($0) }
            } else {
                name = method.kotlinConstructorParameterNames.map { "`\($0[index])`" } ?? "p\(index)"
                nullable = parameter.referenceName.map(Self.boxedJavaPrimitives.contains) == true
                suspendSourceType = nil
            }
            let parameterType: String
            if let generic = method.genericResultParameter, generic.classParameterIndices.contains(index) {
                parameterType = "java.lang.Class<`\(generic.name)`>"
            } else if let variable = classTypeVariables?.parameters[index] ?? classTypeVariableSubstitution(for: method)?.parameters[index] {
                parameterType = "`\(variable)`"
            } else if isVararg, let name = parameter.referenceName, let element = arrayElementType(name) {
                parameterType = kotlinType(element)
            } else {
                parameterType = javaTypes?[index + (droppingReceiver ? 1 : 0)] ?? kotlinType(parameter)
            }
            let metadataType = suspend == nil && !droppingReceiver
                ? method.kotlinConstructorParameterSourceTypes.flatMap { $0.indices.contains(index) ? $0[index] : nil }
                : nil
            return (isVararg ? "vararg " : "") + name + ": "
                + (suspendSourceType ?? metadataType ?? (parameterType + (nullable ? "?" : "")))
        }.joined(separator: ", ")
    }

    private struct OverrideSignature: Hashable {
        let name: String
        let parameters: Substring

        init(_ method: JVMForeignMethod) {
            name = method.name
            parameters = method.descriptor.prefix(through: method.descriptor.firstIndex(of: ")")!)
        }
    }

    private func overridesParent(_ method: JVMForeignMethod, in info: JVMClassInfo) -> Bool {
        switch (method.name, method.descriptor) {
        case ("toString", "()Ljava/lang/String;"), ("hashCode", "()I"), ("equals", "(Ljava/lang/Object;)Z"):
            return true
        default:
            return overridesParent(OverrideSignature(method), in: info, visited: [])
        }
    }

    private func overridesParent(_ signature: OverrideSignature, in info: JVMClassInfo, visited: Set<String>) -> Bool {
        guard !visited.contains(info.name) else { return false }
        for parentName in ([info.superclass].compactMap { $0 } + info.interfaces) {
            // java.lang.Object maps to kotlin.Any, which only provides
            // toString/hashCode/equals (already handled above). Its other
            // members (clone, finalize, wait, ...) have no Kotlin
            // counterpart, so treating them as overridden parents would
            // emit `override` for declarations that resolve to nothing.
            // The same applies to covered parents that render as Kotlin
            // mapped types (kotlin.Number, kotlin.CharSequence,
            // kotlin.text.Appendable): their Kotlin member sets differ
            // from the erased classfile signatures, so memberDeclarations
            // bridges the differences explicitly instead.
            if parentName == "java/lang/Object" || resolvesToKotlinDecl(parentName)
                || ["kotlin/ranges/ClosedRange", "kotlin/ranges/OpenEndRange"].contains(parentName)
                || parentName.hasPrefix("kotlin/jvm/functions/") && signature.name == "invoke"
                || info.kotlinReadOnlyCollectionSupertypes[parentName] != nil {
                // Only the Kotlin read-only list contract declares subList.
                if parentName == "java/util/List", signature.name == "subList",
                   info.kotlinReadOnlyCollectionSupertypes[parentName] != nil { return true }
                continue
            }
            guard let parent = classes[parentName] else { continue }
            if declaresOverride(signature, in: parent) { return true }
            if overridesParent(signature, in: parent, visited: visited.union([info.name])) { return true }
        }
        return false
    }

    private func declaresOverride(_ signature: OverrideSignature, in owner: JVMClassInfo) -> Bool {
        if let signatures = overrideSignaturesByOwner[owner.name] {
            return signatures.contains(signature)
        }
        // Index wide owners once during stub generation. Small method lists
        // stay cheap to scan, and comparison ignores covariant return types.
        if owner.methods.count < 16 {
            return owner.methods.contains {
                !$0.isStatic && !$0.isConstructor && $0.name == signature.name && OverrideSignature($0) == signature
            }
        }
        let signatures = Set(owner.methods.lazy.filter { !$0.isStatic && !$0.isConstructor }.map(OverrideSignature.init))
        overrideSignaturesByOwner[owner.name] = signatures
        return signatures.contains(signature)
    }

    private func platformType(
        _ type: TypeID, array: SymbolID?, types: TypeSystem, includingArrayElements: Bool = false,
        includingProjectedArguments: Bool = false
    ) -> TypeID {
        switch types.kind(of: type) {
        case let .classType(nominal) where includingArrayElements && nominal.classSymbol == array
            || includingProjectedArguments:
            let arguments = nominal.args.map { argument in
                argument.mapTypes { element in
                    if includingProjectedArguments, case .primitive = types.kind(of: element) {
                        return types.withNullability(.platformType, for: element)
                    }
                    return platformType(element, array: array, types: types, includingArrayElements: true)
                }
            }
            return types.make(.classType(ClassType(
                classSymbol: nominal.classSymbol, args: arguments,
                enclosingTypeArgs: nominal.enclosingTypeArgs, nullability: .platformType
            )))
        case .classType, .stringStruct, .any, .typeParam:
            return types.withNullability(.platformType, for: type)
        default: return type
        }
    }

    private func catalogExtensionMethod(
        named name: String, at site: SourceRange, signature: FunctionSignature,
        in ctx: CompilationContext, sema: SemaModule
    ) -> JVMForeignMethod? {
        guard !ctx.options.stdlibOnly, !ctx.options.jvmClasspath.isEmpty,
              ctx.jvmConsumerEmittedStdlibFiles.contains(site.start.file),
              ctx.jvmTextLibraryBindings[site.start.file] == nil,
              let receiver = signature.receiverType,
              let declaration = topLevelFunction(at: site, in: ctx),
              declaration.receiverType != nil, !declaration.isInline, !declaration.isSuspend,
              let file = ctx.ast?.file(for: site.start.file),
              signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
              signature.reifiedTypeParameterIndices.isEmpty,
              !signature.valueParameterIsVararg.contains(true), !signature.valueParameterHasDefaultValues.contains(true),
              let inputs = try? ([receiver] + signature.parameterTypes).map({ try Self.type($0, sema: sema, ctx: ctx) }),
              let result = try? Self.type(signature.returnType, sema: sema, ctx: ctx) else { return nil }
        let package = file.packageFQName.map(ctx.interner.resolve).joined(separator: "/")
        let descriptor = "(" + inputs.map(\.descriptor).joined() + ")" + result.descriptor
        var selected: JVMForeignMethod?
        for info in classes.values where info.isKotlinFileFacade == true && !info.isKotlinMultifilePart
            && Self.binaryPackage(info.name) == package {
            for method in info.methods where method.isStatic && method.sourceName == name && method.descriptor == descriptor {
                guard matchesCatalogExtension(method, in: info, receiver: receiver, signature: signature,
                                              sema: sema, ctx: ctx) else { continue }
                guard selected == nil else { return nil }
                selected = method
            }
        }
        return selected
    }

    private func bindMethod(_ symbol: SemanticSymbol, in ctx: CompilationContext, sema: SemaModule) throws {
        let array = sema.symbols.lookup(fqName: ["kotlin", "Array"].map(ctx.interner.intern))
        guard let site = symbol.declSite, symbol.kind == .function || symbol.kind == .constructor,
              let signature = sema.symbols.functionSignatureIfKnown(for: symbol.id) else { return }
        let name = symbol.kind == .constructor ? "<init>" : ctx.interner.resolve(symbol.name)
        if symbol.kind == .function, let projection = pluginBindings.projectedCall(file: site.start.file, symbol: symbol.id) {
            methods[symbol.id] = projection.method
            if projection.hasExtensionReceiver { extensionSymbols.insert(symbol.id) }
            return
        }
        if let method = catalogExtensionMethod(named: name, at: site, signature: signature, in: ctx, sema: sema) {
            methods[symbol.id] = method
            extensionSymbols.insert(symbol.id)
            return
        }
        if let sourceClass = sourceClasses[site.start.file],
           let projection = JVMFrameworkClasspathExposureRules.supplementalMethodProjection(sourceClass, named: name, in: self),
           projection.bind(name: name, symbol: symbol.id, in: self) {
            return
        }
        let parent = sema.symbols.parentSymbol(for: symbol.id).flatMap(sema.symbols.symbol)
        let sourceClass = sourceClasses[site.start.file]
        let topLevel = sourceClass != nil || ctx.externalJVMFacadeFiles.contains(site.start.file)
            ? topLevelFunction(at: site, in: ctx) : nil
        let isTopLevel = topLevel != nil || parent?.kind == .package
        // Nested stubs share the outer class's file, so sourceClasses
        // alone cannot identify the declaring classfile. Walk the
        // nominal parent chain to the nearest class that has one
        // (a synthesized Companion object resolves to its outer class).
        // Top-level extensions may have their receiver as semantic parent.
        var owner = isTopLevel ? nil : sema.symbols.parentSymbol(for: symbol.id)
        var info: JVMClassInfo?
        while let candidate = owner, let candidateSymbol = sema.symbols.symbol(candidate),
              [.class, .interface, .object, .enumClass, .annotationClass].contains(candidateSymbol.kind) {
            if let found = classes[Self.binaryName(candidate, sema: sema, ctx: ctx)] { info = found; break }
            owner = sema.symbols.parentSymbol(for: candidate)
        }
        guard let info = info ?? sourceClass else { return }
        if !ctx.options.stdlibOnly, info.name == "kotlin/Result" { return }
        let isExtension = topLevel?.receiverType != nil || symbol.flags.contains(.memberExtension)
        if isExtension { extensionSymbols.insert(symbol.id) }
        if let method = facadeMethodsByRange[site] {
            methods[symbol.id] = method.logicalSuspendMethod ?? method
            // A physical suspend helper already has a continuation. Keep it
            // out of the direct foreign-call table: the existing logical
            // default reference emits it at coroutine state-machine lowering.
            if method.kotlinSuspendFunction == nil {
                importedDefaultMethods[symbol.id] = defaultArgumentMethod(for: method, in: info)
            }
            pluginBindings.record(JVMFrameworkClasspathExposureRules.facadeBindingFacts(method, in: self), for: symbol.id)
            return
        }
        let receiverTypes = isExtension ? signature.receiverType.map { [$0] } ?? [] : []
        let descriptorTypes = try (receiverTypes + signature.parameterTypes).enumerated().map { index, type -> JVMValueType in
            let mapped = try Self.type(type, sema: sema, ctx: ctx)
            let valueIndex = index - receiverTypes.count
            guard valueIndex >= 0,
                  signature.valueParameterIsVararg.indices.contains(valueIndex),
                  signature.valueParameterIsVararg[valueIndex]
            else { return mapped }
            let component: JVMValueType
            if case .typeParam = sema.types.kind(of: type) { component = mapped.boxedCarrier }
            else { component = mapped }
            return .reference("[" + component.descriptor, nullable: false)
        }
        let parameters = descriptorTypes.map(\.descriptor).joined()
        let continuation = signature.isSuspend ? "Lkotlin/coroutines/Continuation;" : ""
        let descriptor = "(" + parameters + continuation + ")"
        let parentName = parent.map { ctx.interner.resolve($0.name) }
        let isNamedStaticContainer = staticCompanionObjectName(for: info).map { parentName == $0 } ?? false
        let isCompanionMember = parentName == "Companion"
        let staticMember = isTopLevel
            || (isCompanionMember && !info.name.hasSuffix("$Companion"))
            || isNamedStaticContainer
        if symbol.kind == .constructor, !info.kotlinValueClassConstructors.isEmpty {
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) } }
            let matching = info.kotlinValueClassConstructors.filter { candidate in
                descriptorTypes.count == candidate.source.parameters.count
                    && candidate.source.parameters.compactMap(\.name) == labels
                    && zip(candidate.adapter.parameters, descriptorTypes).allSatisfy { physical, logical in
                        logical.descriptor == physical.descriptor
                            || importedValueCarrier(for: logical)?.descriptor == physical.descriptor
                    }
            }
            if matching.count == 1, let constructor = matching.first {
                methods[symbol.id] = constructor.adapter
                return
            }
        }
        if symbol.kind == .constructor, !info.kotlinLoweredConstructors.isEmpty {
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) } }
            let matching = info.kotlinLoweredConstructors.filter { candidate in
                descriptorTypes.count == candidate.source.parameters.count
                    && candidate.source.parameters.compactMap(\.name) == labels
                    && candidate.entry.parameters.prefix(descriptorTypes.count).enumerated().allSatisfy { index, parameter in
                        let logical = descriptorTypes[index]
                        return logical.descriptor == parameter.descriptor
                            || importedValueCarrier(for: logical)?.descriptor == parameter.descriptor
                    }
            }
            if matching.count == 1, let constructor = matching.first {
                let ordinary = constructor.entry
                if ordinary.descriptor == constructor.source.descriptor {
                    methods[symbol.id] = ordinary
                    importedConstructorDefaults[symbol.id] = constructor.defaults
                    return
                }
                methods[symbol.id] = JVMForeignMethod(
                    owner: ordinary.owner, name: ordinary.name, descriptor: constructor.source.descriptor,
                    parameters: Array(ordinary.parameters.dropLast()), result: ordinary.result,
                    isStatic: false, isInterface: false, isAbstract: false
                )
                importedValueParameterConstructors[symbol.id] = (ordinary, constructor.defaults)
                return
            }
        }
        let candidates: [JVMForeignMethod]
        if let indexed = methodsByOwnerAndName[info.name] {
            candidates = indexed[name] ?? []
        } else if info.methods.count >= 24 {
            let indexed = Dictionary(grouping: info.methods, by: { memberSourceName(for: $0) })
            methodsByOwnerAndName[info.name] = indexed
            candidates = indexed[name] ?? []
        } else {
            candidates = info.methods
        }
        if !staticMember, !signature.isSuspend, JVMKotlinFunction.valueOperators.contains(name) {
            let logicalParameters = descriptorTypes.map(\.descriptor)
            let valueOperators = info.methods.filter {
                $0.sourceName == name && $0.kotlinFunction?.valueOperatorParameterDescriptors == logicalParameters
            }
            if valueOperators.count == 1 {
                methods[symbol.id] = valueOperators[0]
                return
            }
        }
        if !staticMember, !signature.isSuspend {
            let logicalParameters = descriptorTypes.map(\.descriptor)
            if isExtension, let receiver = descriptorTypes.first {
                let extensions = info.methods.filter { method in
                    !method.isStatic && method.sourceName == name
                        && method.kotlinFunction?.mangledExtensionReceiverDescriptor == receiver.descriptor
                        && method.parameters.dropFirst().map(\.descriptor) == Array(logicalParameters.dropFirst())
                }
                if extensions.count == 1 {
                    methods[symbol.id] = extensions[0]
                    return
                }
            }
            let mangledMembers = info.methods.filter { method in
                let descriptors = method.kotlinFunction?.mangledMemberParameterDescriptors ?? method.kotlinFunction?.valueMemberParameterDescriptors
                guard method.sourceName == name, descriptors == logicalParameters else { return false }
                // A value class and its underlying type share an erased
                // descriptor (`Dp` erases to `F`), so descriptor equality
                // alone would also match `foo(Float)` calls against a
                // mangled `foo(Dp)` candidate — require the declared Kotlin
                // parameter names to agree too.
                guard let params = method.kotlinFunction?.parameters,
                      params.count == signature.parameterTypes.count else { return false }
                return zip(params, signature.parameterTypes).allSatisfy { param, callType in
                    // `fixture.Box<kotlin.String>` must compare as `Box`:
                    // drop generic arguments before taking the last path
                    // component, or `.last` returns `String>`.
                    let declaredName = param.sourceType
                        .split(separator: "<").first
                        .flatMap { $0.split(separator: ".").last }
                        .map(String.init)?
                        .replacingOccurrences(of: "?", with: "")
                    guard let declared = declaredName,
                          case let .classType(nominal) = sema.types.kind(of: callType),
                          let symbol = sema.symbols.symbol(nominal.classSymbol)
                    else { return true }
                    return ctx.interner.resolve(symbol.name) == declared
                }
            }
            if mangledMembers.count == 1 {
                methods[symbol.id] = mangledMembers[0]
                return
            }
        }
        let names = signature.valueParameterSymbols.map { sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) } }
        let pluginBinding = JVMFrameworkClasspathExposureRules.candidateBinding(
            classpath: self, site: site, name: name, names: names, signature: signature,
            descriptorTypes: descriptorTypes, sema: sema, ctx: ctx
        )
        if !staticMember, let selection = pluginBinding.selectMember(from: candidates) {
            let method = selection.method
            methods[symbol.id] = method
            pluginBindings.record(selection.facts, for: symbol.id)
            if selection.requiresDefaults, signature.valueParameterHasDefaultValues.contains(true) {
                importedDefaultMethods[symbol.id] = defaultArgumentMethod(for: method, in: classes[method.owner] ?? info)
            }
            return
        }
        guard let method = candidates.first(where: {
            let match = pluginBinding.matchOrdinaryCandidate($0)
            return $0.kotlinFunction?.mangledMemberParameterDescriptors == nil
                && match.eligible
                && memberSourceName(for: $0) == name && ($0.kotlinSuspendFunction != nil) == signature.isSuspend
                && ($0.descriptor.hasPrefix(descriptor) || pluginBinding.matchesAlternateABI($0, callbackParameters: match.callbackParameters))
                && ($0.isStatic == staticMember || info.isKotlinObject)
        }) else { return }
        pluginBindings.record(pluginBinding.ordinaryFacts(for: method), for: symbol.id)
        if let logical = method.logicalSuspendMethod {
            // The call IR holds the logical signature. Coroutine lowering
            // restores the classfile ABI and supplies its own continuation.
            methods[symbol.id] = logical
            return
        }
        methods[symbol.id] = method
        if method.isPackagePrivate, let file = ctx.ast?.file(for: site.start.file) {
            sema.symbols.setJVMPackageAccess(file.packageFQName, for: symbol.id)
        }
        if signature.valueParameterHasDefaultValues.contains(true) {
            let owner = classes[method.owner] ?? info
            let companion = isCompanionMember && method.isStatic ? kotlinCompanion(of: info) : nil
            let companionMethod = companion?.methods.first {
                !$0.isStatic && $0.name == method.name && $0.descriptor == method.descriptor
            }
            importedDefaultMethods[symbol.id] = defaultArgumentMethod(for: method, in: owner)
                ?? companion.flatMap { c in companionMethod.flatMap { m in defaultArgumentMethod(for: m, in: c) } }
        }
        if info.isKotlinFileFacade == nil, method.kotlinFunction == nil {
            sema.symbols.markJVMJavaMethod(symbol.id)
        }
        // Physical Java binding and the authored Kotlin source signature are
        // independent. A trusted profile row may explicitly retain its
        // signature to satisfy its Kotlin supertype contract.
        let preservesJDKSignature = method.preservesAuthoredSignature
            && ctx.sourceManager.jvmProvenance(of: site.start.file) == .jdkPlatform
            && sourceClass?.name == method.owner && info.name == method.owner
        if !preservesJDKSignature, !JVMStdlibCatalog.preservesAuthoredMemberSignature(
            file: site.start.file, ownerFQName: parent?.fqName ?? [], in: ctx
        ) {
            func importedType(
                _ type: TypeID, includingArrayElements: Bool = false, includingProjectedArguments: Bool = false
            ) throws -> TypeID {
                if case let .classType(nominal) = sema.types.kind(of: type),
                   try Self.callableReferenceSupertype(nominal, sema: sema, ctx: ctx) != nil,
                   kotlinFunction(method) != nil {
                    return type
                }
                return platformType(
                    type, array: array, types: sema.types, includingArrayElements: includingArrayElements,
                    includingProjectedArguments: includingProjectedArguments
                )
            }
            let returnType: TypeID
            let collectionResult = javaCollectionResult(method)
            let collectionView = method.isStatic && method.owner == "java/util/Collections"
                && ctx.sourceManager.jvmProvenance(of: site.start.file) == .jdkPlatform
                && signature.javaCollectionViewTypes(types: sema.types, argumentNullability: .nonNull) != nil
            if method.isConstructor {
                returnType = signature.returnType
            } else if collectionResult == .previousValue {
                returnType = sema.types.withNullability(.nullable, for: signature.returnType)
            } else {
                returnType = try importedType(
                    signature.returnType,
                    includingArrayElements: info.isKotlinFileFacade == nil,
                    includingProjectedArguments: collectionResult == .comparator || collectionResult == .mutableEntry || collectionView
                )
            }
            sema.symbols.setFunctionSignature(FunctionSignature(
                receiverType: try signature.receiverType.map { try importedType($0) },
                contextReceiverTypes: signature.contextReceiverTypes, contextParameterSymbols: signature.contextParameterSymbols,
                contextParameterTypes: signature.contextParameterTypes, parameterTypes: try signature.parameterTypes.map { type in
                    method.kotlinFunction != nil && sema.types.nullability(of: type) == .nullable
                        ? type : try importedType(
                            type, includingArrayElements: info.isKotlinFileFacade == nil,
                            includingProjectedArguments: collectionView
                        )
                },
                returnType: returnType, isSuspend: signature.isSuspend, canThrow: false,
                valueParameterSymbols: signature.valueParameterSymbols,
                valueParameterUnsafeVarianceTypeParameterSymbols: signature.valueParameterUnsafeVarianceTypeParameterSymbols,
                valueParameterHasDefaultValues: signature.valueParameterHasDefaultValues,
                valueParameterIsVararg: signature.valueParameterIsVararg,
                valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn,
                hasExplicitInlineParameterMetadata: signature.hasExplicitInlineParameterMetadata,
                hasStableParameterNames: signature.hasStableParameterNames,
                typeParameterSymbols: signature.typeParameterSymbols, reifiedTypeParameterIndices: signature.reifiedTypeParameterIndices,
                typeParameterUpperBoundsList: signature.typeParameterUpperBoundsList, classTypeParameterCount: signature.classTypeParameterCount
            ), for: symbol.id)
        }
    }

    /// Foreign stubs enter the normal lookup tables with their source headers.
    /// Resolve their classfile descriptors and platform types when a signature
    /// is requested, including requests made by override checking or codegen.
    func bind(in ctx: CompilationContext, sema: SemaModule) throws {
        boundSymbols = sema.symbols
        let allSymbols = sema.symbols.allSymbols()
        // Only classfile-imported declarations use deferred signature binding.
        // The JDK platform projections also populate sourceClasses, but do not
        // enter declarationFiles and must continue through the eager route.
        let foreignFiles = declarationFiles
        classpathStubFiles = foreignFiles
        facadeMethodsByRange = [:]
        pluginBindings.resetEagerSymbols()
        if let ast = ctx.ast {
            for file in ast.files {
                if let getters = kotlinFacadeGetters[file.fileID] {
                    let properties = file.topLevelDecls.filter { declaration in
                        if case let .propertyDecl(property) = ast.arena.decl(declaration) { return !property.modifiers.contains(.const) }
                        return false
                    }
                    if properties.count == getters.count {
                        for (declaration, getter) in zip(properties, getters) {
                            if let symbol = sema.bindings.declSymbol(for: declaration) {
                                importedTopLevelGetters[symbol] = getter
                            }
                        }
                    }
                }
                guard let methods = kotlinFacadeMethods[file.fileID] else { continue }
                let functions = file.topLevelDecls.compactMap { declaration -> FunDecl? in
                    guard case let .funDecl(function) = ast.arena.decl(declaration) else { return nil }
                    return function
                }
                guard functions.count == methods.count else { continue }
                // Top-level Kotlin facade stubs are emitted in classfile order.
                // Their logical signature can differ from the physical descriptor.
                for (function, method) in zip(functions, methods)
                    where method.kotlinFunction != nil || method.kotlinSuspendFunction != nil {
                    facadeMethodsByRange[function.range] = method
                }
            }
        }
        var deferred: Set<SymbolID> = []
        for symbol in allSymbols where symbol.kind == .function || symbol.kind == .constructor {
            if let site = symbol.declSite, foreignFiles.contains(site.start.file) {
                deferred.insert(symbol.id)
            } else {
                try bindMethod(symbol, in: ctx, sema: sema)
            }
        }
        let array = sema.symbols.lookup(fqName: ["kotlin", "Array"].map(ctx.interner.intern))
        let collectionsPackage = ["kotlin", "collections"].map(ctx.interner.intern)
        for name in ["Iterable", "Iterator", "Collection", "List", "ListIterator", "Set", "Map"] {
            if let readOnly = sema.symbols.lookup(fqName: collectionsPackage + [ctx.interner.intern(name)]),
               let mutable = sema.symbols.lookup(fqName: collectionsPackage + [ctx.interner.intern("Mutable" + name)]) {
                sema.symbols.jvmMutableCollectionViews[readOnly] = mutable
            }
        }
        for symbol in sema.symbols.allSymbols() where symbol.kind == .property {
            guard let site = symbol.declSite, sourceClasses[site.start.file] != nil,
                  let owner = sema.symbols.parentSymbol(for: symbol.id),
                  let info = classes[Self.binaryName(owner, sema: sema, ctx: ctx)],
                  info.isKotlinFileFacade == nil,
                  let type = sema.symbols.propertyType(for: symbol.id) else { continue }
            let name = ctx.interner.resolve(symbol.name)
            let capital = String(name.prefix(1)).uppercased() + name.dropFirst()
            let getterName = name.hasPrefix("is") && name.dropFirst(2).first?.isUppercase == true ? name : "get" + capital
            let getters = info.methods.filter {
                !$0.isStatic && $0.parameters.isEmpty
                    && ($0.name == getterName || Self.javaGetterPropertyName($0.name) == name)
            }
            let field = info.fields.first { $0.name == name && info.isRuntimeInstanceField($0) }
            let isBean = !getters.isEmpty
            let isField = field != nil
            let isPackagePrivate = field?.isPackagePrivate ?? (isBean && getters.allSatisfy(\.isPackagePrivate))
            if isPackagePrivate, let file = ctx.ast?.file(for: site.start.file) {
                sema.symbols.setJVMPackageAccess(file.packageFQName, for: symbol.id)
            }
            guard isBean || isField else { continue }
            let boxedPrimitive = getters.contains {
                $0.result.referenceName.map(Self.boxedJavaPrimitives.contains) == true
            }
            let propertyType = boxedPrimitive ? sema.types.withNullability(.platformType, for: type)
                : platformType(type, array: array, types: sema.types, includingArrayElements: true)
            sema.symbols.setPropertyType(propertyType, for: symbol.id)
            if isBean && !isField { sema.symbols.markJVMJavaBeanProperty(symbol.id) }
            // A Java Map field can be read as MutableMap and assigned a
            // read-only Map. Both views erase to java.util.Map.
            if let field, !field.isFinal, field.descriptor == "Ljava/util/Map;",
               case let .classType(map) = sema.types.kind(of: propertyType),
               let readOnly = sema.symbols.lookup(fqName: collectionsPackage + [ctx.interner.intern("Map")]),
               sema.symbols.jvmMutableCollectionViews[readOnly] == map.classSymbol {
                sema.symbols.jvmJavaFieldWriteTypes[symbol.id] = sema.types.make(.classType(ClassType(
                    classSymbol: readOnly, args: map.args, nullability: map.nullability
                )))
            }
        }
        sema.symbols.deferFunctionSignatures(deferred) { [weak self, weak ctx, weak sema] id in
            guard let self, let ctx, let sema, let symbol = sema.symbols.symbol(id) else { return }
            do {
                try self.bindMethod(symbol, in: ctx, sema: sema)
            } catch {
                ctx.diagnostics.error(
                    "KSWIFTK-JVM-0003", "Cannot bind JVM classpath: \(error)", range: symbol.declSite
                )
            }
        }
        for symbol in sema.symbols.allSymbols() where symbol.kind == .function {
            guard let parent = sema.symbols.parentSymbol(for: symbol.id).flatMap(sema.symbols.symbol),
                  parent.fqName == KnownCompilerNames(interner: ctx.interner).kotlinAnyFQName,
                  let signature = sema.symbols.functionSignature(for: symbol.id) else { continue }
            let name = ctx.interner.resolve(symbol.name)
            guard ["toString", "hashCode", "equals"].contains(name) else { continue }
            let parameters = try signature.parameterTypes.map { try Self.type($0, sema: sema, ctx: ctx) }
            let result = try Self.type(signature.returnType, sema: sema, ctx: ctx)
            let descriptor = "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor
            methods[symbol.id] = JVMForeignMethod(owner: "java/lang/Object", name: name, descriptor: descriptor, parameters: parameters, result: result, isStatic: false, isInterface: false, isAbstract: false)
        }
        bindJDKResourceMethods(in: ctx, sema: sema)
        try bindJDKFileMembers(in: ctx, sema: sema)
    }
    private func topLevelFunction(at site: SourceRange, in ctx: CompilationContext) -> FunDecl? {
        guard let ast = ctx.ast,
              let file = ast.file(for: site.start.file) else { return nil }
        for declaration in file.topLevelDecls {
            guard case let .funDecl(function) = ast.arena.decl(declaration), function.range == site else { continue }
            return function
        }
        return nil
    }
    static func type(_ id: TypeID, sema: SemaModule, ctx: CompilationContext) throws -> JVMValueType {
        switch sema.types.kind(of: id) {
        case let .intersection(parts):
            let concrete = parts.first { part in
                switch sema.types.kind(of: part) { case .primitive, .stringStruct: return true; case let .classType(t): return sema.symbols.symbol(t.classSymbol)?.kind != .interface; default: return false }
            } ?? parts.first { part in
                switch sema.types.kind(of: part) { case .typeParam, .any: return false; default: return true }
            } ?? parts.first
            guard let concrete else { throw JVMFrontendError(message: "Empty JVM intersection type.") }
            return try Self.type(concrete, sema: sema, ctx: ctx)
        case let .kClassType(t): return .reference("kotlin/reflect/KClass", nullable: t.nullability != .nonNull)
        case .unit: return .unit
        case .nothing(.nonNull): return .reference("java/lang/Void", nullable: false)
        case .nullableUnit: return .reference("kotlin/Unit", nullable: true)
        case .platformUnit: return .reference("kotlin/Unit", nullable: true, platform: true)
        case .nothing(.nullable), .nothing(.platformType): return .reference("java/lang/Object", nullable: true)
        case let .any(nullability): return .reference("java/lang/Object", nullable: nullability != .nonNull, platform: nullability == .platformType)
        case let .stringStruct(nullability): return nullability == .nonNull ? .string : .reference("java/lang/String", nullable: true, platform: nullability == .platformType)
        case let .functionType(function):
            let inputs = function.contextReceivers + function.params
            let arity = inputs.count + (function.receiver == nil ? 0 : 1) + (function.isSuspend ? 1 : 0)
            guard !inputs.contains(where: { if case .unit = sema.types.kind(of: $0) { return true }; return false }),
                  arity <= 22 else { throw JVMFrontendError(message: "JVM M7 supports Function0 through Function22, including a suspend continuation, without Unit parameters.") }
            return .reference("kotlin/jvm/functions/Function" + String(arity), nullable: function.nullability != .nonNull)
        case let .typeParam(parameter):
            if let bound = sema.symbols.typeParameterUpperBound(for: parameter.symbol) {
                if case let .typeParam(other) = sema.types.kind(of: bound), other.symbol == parameter.symbol { return .reference("java/lang/Object", nullable: true) }
                let upper = try Self.type(bound, sema: sema, ctx: ctx)
                // Final primitive bounds use primitive JVM descriptors. A
                // nullable use or nullable bound still requires its wrapper.
                let erased = parameter.nullability == .nonNull && (upper.isNumeric || upper == .boolean)
                    ? upper : upper.boxedCarrier
                if parameter.nullability == .nullable, let name = erased.referenceName { return .reference(name, nullable: true) }
                return erased
            }
            return .reference("java/lang/Object", nullable: true)
        case let .primitive(p, n) where n != .nonNull:
            if let name = JVMValueType.primitive(p).unsignedName { return .reference(name, nullable: true) }
            guard let wrapper = wrappers[p.kotlinName] else { throw JVMFrontendError(message: "Unsupported boxed JVM primitive.") }
            return .reference("java/lang/" + wrapper, nullable: true, platform: n == .platformType)
        case let .classType(type):
            if let base = try callableReferenceSupertype(type, sema: sema, ctx: ctx) {
                return try Self.type(sema.types.make(.classType(base)), sema: sema, ctx: ctx)
            }
            guard let symbol = sema.symbols.symbol(type.classSymbol) else { throw JVMClassfileFormatError() }
            let name = Self.binaryName(symbol.id, sema: sema, ctx: ctx)
            // Sema keeps `Any()` typed as the nominal kotlin.Any disguise
            // symbol rather than `.any`; it is still java.lang.Object here.
            if name == "kotlin/Any" { return .reference("java/lang/Object", nullable: type.nullability != .nonNull, platform: type.nullability == .platformType) }
            if symbol.kind == .object,
               let site = symbol.declSite, ctx.sourceManager.origin(of: site.start.file) == .residualStdlib,
               let parent = sema.symbols.parentSymbol(for: symbol.id).flatMap(sema.symbols.symbol), parent.kind == .class,
               name.hasSuffix("$Companion") {
                let outer = String(name.dropLast("$Companion".count))
                if ctx.jvmImports?.classes[outer] != nil {
                    let importedName = ctx.jvmImports?.hasClassFile(name) == true ? name : outer
                    return .reference(importedName, nullable: type.nullability != .nonNull)
                }
            }
            if name == "kotlin/Array" {
                guard let arg = type.args.first else { throw JVMFrontendError(message: "JVM Array needs an element type.") }
                let element = try argumentType(arg, sema: sema, ctx: ctx)
                let descriptor = "[" + element.descriptor
                guard descriptor.prefix(while: { $0 == "[" }).count <= 255 else { throw JVMFrontendError(message: "JVM arrays support at most 255 dimensions.") }
                return .reference(descriptor, nullable: type.nullability != .nonNull)
            }
            let runtimeClassAliasKey = symbol.fqName.map(ctx.interner.resolve).joined(separator: "/")
            if ctx.jvmRuntimeClassAliases[runtimeClassAliasKey] == nil, name.hasPrefix("kotlin/"), let p = [PrimitiveType.uint, .ulong, .ubyte, .ushort].first(where: { name == "kotlin/" + $0.kotlinName + "Array" }) { return .unsignedArray(p, nullable: type.nullability != .nonNull) }
            if let element = primitiveArrays[String(name.dropFirst(7))], name.hasPrefix("kotlin/") { return .reference("[" + element.descriptor, nullable: type.nullability != .nonNull) }
            // Result's non-null logical value may carry a successful null.
            if name == "kotlin/Result" {
                if ctx.options.stdlibOnly || type.nullability != .nonNull {
                    return .reference(name, nullable: type.nullability != .nonNull)
                }
                return .reference("java/lang/Object", nullable: true)
            }
            if let mapped = builtinName(name) { return .reference(mapped, nullable: type.nullability != .nonNull) }
            // `.user` and `.residualStdlib` files both carry real JVM class
            // contracts (declarations injected for consumer compiles describe
            // stdlib-jar ABI types), so either origin may produce a reference.
            guard ctx.jvmImports?.classes[name] != nil || symbol.declSite.map({ [.user, .residualStdlib].contains(ctx.sourceManager.origin(of: $0.start.file)) && (symbol.kind == .class || symbol.kind == .interface || symbol.kind == .object || symbol.kind == .enumClass || symbol.kind == .annotationClass) }) == true else {
                let owner = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                throw JVMFrontendError(message: "Unsupported JVM reference type: \(name) used by \(owner)")
            }
            return .reference(name, nullable: type.nullability != .nonNull, platform: type.nullability == .platformType)
        case let .primitive(p, .nonNull):
            return .primitive(p)
        default: break
        }
        throw JVMFrontendError(message: "Unsupported JVM value type: \(sema.types.kind(of: id))")
    }
}

private extension JVMForeignMethod {
    var sourceResult: JVMValueType { kotlinSuspendFunction?.result ?? result }
    var sourceParameters: [JVMValueType] {
        kotlinSuspendFunction == nil ? parameters : Array(parameters.dropLast())
    }
}

extension JVMForeignMethod {
    var logicalSuspendMethod: JVMForeignMethod? {
        guard let suspend = kotlinSuspendFunction else { return nil }
        // Coroutine lowering supplies the continuation and restores the physical descriptor.
        return JVMForeignMethod(
            owner: owner, name: name,
            descriptor: "(" + sourceParameters.map(\.descriptor).joined() + ")" + suspend.result.descriptor,
            parameters: sourceParameters, result: suspend.result,
            isStatic: isStatic, isInterface: isInterface, isAbstract: isAbstract,
            isFinal: isFinal, isSuspend: true, isProtected: isProtected
        )
    }
}
