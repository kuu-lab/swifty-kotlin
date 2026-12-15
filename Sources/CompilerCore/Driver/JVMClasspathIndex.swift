import Foundation

/// Classpath lookup follows the caller's entry order. ZIP decoding is shared
/// with KLIB, including bounded entry reads and CRC validation.
final class JVMClasspathIndex {
    static let composeIntrinsicPath = "<kswiftk-jvm-import>/compose-intrinsics.kt"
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
    var importedComposableParameters: [SymbolID: Set<Int>] = [:]
    var importedTopLevelGetters: [SymbolID: JVMForeignMethod] = [:]
    private var kotlinFacadeMethods: [FileID: [JVMForeignMethod]] = [:]
    private var facadeMethodsByRange: [SourceRange: JVMForeignMethod] = [:]
    private var kotlinFacadeGetters: [FileID: [JVMForeignMethod]] = [:]
    var composeStaticContracts: [FileID: (method: JVMForeignMethod, composable: JVMCompose.ImportedCall?)] = [:]
    var importedComposeCalls: [SymbolID: JVMCompose.ImportedCall] = [:]
    var importedComposableSymbols: Set<SymbolID> = []
    var glanceActivityFile: FileID?
    var oneTimeWorkRequestBuilderFile: FileID?
    var contextServiceFile: FileID?
    var hiltViewModelFile: FileID?
    var activityViewModelFile: FileID?
    var composeContentSymbols: Set<SymbolID> = []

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
    private(set) var hasComposeRuntime = false
    private(set) var metroDeclarationsFile: FileID?
    private var hasMetroRuntime: Bool {
        classes[JVMMetro.facade] != nil
            && classes[JVMMetro.package + "DependencyGraph"]?.isAnnotation == true
            && classes[JVMMetro.package + "DependencyGraph$Factory"]?.isAnnotation == true
    }

    private func detectsComposeRuntime() -> Bool {
        guard let composer = classes[JVMCompose.composer], composer.isInterface,
              classes[ComposePlugin.composableFQName.replacingOccurrences(of: ".", with: "/")]?.isAnnotation == true
        else { return false }
        return composer.methods.contains { $0.name == JVMCompose.begin && $0.descriptor == "(I)V" && !$0.isStatic }
            && composer.methods.contains { $0.name == JVMCompose.end && $0.descriptor == "()V" && !$0.isStatic }
    }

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
        let descriptors = JVMDescriptorCache()
        var seen: Set<String> = []
        func insert(_ info: JVMClassInfo, isLazy: Bool = false) {
            guard seen.insert(info.name).inserted else { return }
            result.hierarchyClasses[info.name] = info
            if isLazy { result.lazyClassNames.insert(info.name) }
        }
        for classFile in platformClassFiles {
            insert(try Self.readClass(Array(classFile.contents), path: classFile.path, descriptorCache: descriptors))
        }
        result.lazyClassNames.formUnion(result.hierarchyClasses.keys)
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
                        try readArchive(data, descriptorCache: descriptors, archiveJobs: archiveJobs) { decoded.append($0) }
                        return decoded
                    }
                    classes.forEach { insert($0, isLazy: isLazy) }
                } else {
                    try readArchive(data, descriptorCache: descriptors, archiveJobs: archiveJobs) { insert($0, isLazy: isLazy) }
                }
            }
        }
        // Preserve an explicitly supplied resource class, including when its
        // JAR will be dexed along with the application.
        for (path, data) in fallbackClassFiles where !seen.contains(String(path.dropLast(".class".count))) {
            insert(try readClass(Array(data), path: path, descriptorCache: descriptors))
            result.fallbackClassFiles.append((path, data))
        }
        result.linkKotlinMultifileFacades()
        result.indexInnerClasses()
        for var info in result.hierarchyClasses.values where result.isImportableClassifier(info.name, visited: []) {
            if !sourcePackages.contains(binaryPackage(info.name)) {
                info.methods.removeAll(where: \.isPackagePrivate)
                info.fields.removeAll(where: \.isPackagePrivate)
            }
            result.classes[info.name] = info
        }
        result.hasComposeRuntime = result.detectsComposeRuntime()
        if result.hasComposeRuntime {
            result.lazyClassNames.formUnion(result.classes.keys.filter { $0.hasPrefix("androidx/compose/") })
        }
        if result.hasMetroRuntime {
            result.lazyClassNames.formUnion(result.classes.keys.filter { $0.hasPrefix(JVMMetro.package) })
        }
        let eagerClasspathMemberCount = result.classes.values.reduce(0) { count, info in
            result.lazyClassNames.contains(info.name) ? count : count + 1 + info.methods.count + info.fields.count
        }
        if eagerClasspathMemberCount >= automaticLazyClasspathMemberLimit {
            // Eager stubs for a classpath this large can exhaust the synthetic
            // symbol band. Keep every class indexed, but emit only the classes
            // reachable from user sources and eager signatures. Explicitly
            // supplied fallback classes are not classpath entries and stay eager.
            let fallbackClassNames = Set(result.fallbackClassFiles.map {
                String($0.0.dropLast(".class".count))
            })
            result.lazyClassNames.formUnion(Set(result.hierarchyClasses.keys).subtracting(fallbackClassNames))
        }
        result.importInheritedMembers(for: Set(result.classes.keys).subtracting(result.lazyClassNames))
        return result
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
            throw JVMClassReader.Invalid()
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

            var inheritedMethods: [String: JVMForeignMethod] = [:]
            var inheritedMethodOrder: [String] = []
            var visitedSuperclasses: Set<String> = [facade.name]
            var nextSuperclass = facade.superclass
            while let superclassName = nextSuperclass,
                  visitedSuperclasses.insert(superclassName).inserted,
                  let superclass = hierarchyClasses[superclassName] {
                if multifilePartNames.contains(superclassName), superclass.isKotlinMultifilePart {
                    for method in superclass.methods where method.isStatic
                        && (method.kotlinFunction != nil || method.kotlinSuspendFunction != nil) {
                        let signature = method.name + method.descriptor
                        if inheritedMethods[signature] == nil {
                            inheritedMethodOrder.append(signature)
                            inheritedMethods[signature] = method
                        }
                    }
                }
                nextSuperclass = superclass.superclass
            }

            var facadeSignatures = Set(facade.methods.filter(\.isStatic).map { $0.name + $0.descriptor })
            var defaultArgumentSignatures = Set(facade.defaultArgumentMethods.map { $0.name + $0.descriptor })
            for signature in inheritedMethodOrder where facadeSignatures.insert(signature).inserted {
                guard let method = inheritedMethods[signature] else { continue }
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
              !JVMMetro.hidesFromSource(info) else { return false }
        if let entry = innerClassMetadata[name] {
            guard let outer = entry.outerName, let shortName = entry.innerName,
                  [UInt16(1), UInt16(4)].contains(entry.access & 0x0007), entry.access & 0x1000 == 0,
                  JVMProgramBuilder.isIdentifier(shortName), name.hasPrefix(outer + "$"),
                  isImportableClassifier(outer, visited: visited.union([name])) else { return false }
            return true
        }
        guard info.flags & 1 != 0 || sourcePackages.contains(Self.binaryPackage(name)),
              !name.contains("$"),
              name.split(separator: "/").allSatisfy({ JVMProgramBuilder.isIdentifier(String($0)) }) else { return false }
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
            var parents: [String] = []
            if !info.isInterface, let base = info.superclass,
               (classes[base] != nil || coveredSourceSupertype(base) || sourceClassNames.contains(base) || mappedJavaException(base) != nil),
               let mapped = superclassReference(base, child: info) {
                parents.append(mapped)
            }
            parents += info.interfaces.filter {
                classes[$0] != nil || coveredSourceSupertype($0) || sourceClassNames.contains($0)
                    || info.kotlinReadOnlyCollectionSupertypes[$0] != nil || $0 == "java/util/List"
            }.compactMap { supertypeReference($0, child: info) }
            parents = uniqueSupertypes(parents)
            if !parents.isEmpty { source += " : " + parents.joined(separator: ", ") }
            let bounds = classTypeParameterBounds(info).bounds
            if !bounds.isEmpty { source += " where " + bounds.joined(separator: ", ") }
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

    private func staticFieldDeclarations(_ info: JVMClassInfo, excluding: Set<String> = []) -> String {
        info.fields.compactMap { field -> String? in
            guard !excluding.contains(field.name),
                  field.isPublic, field.isStatic, field.access & 0x4000 == 0,
                  field.constantValue == nil, JVMProgramBuilder.isIdentifier(field.name),
                  let type = try? JVMDescriptor.parse("()" + field.descriptor).1,
                  field.descriptor != "L\(info.name)$\(field.name);",
                  expose(type) || field.isFinal && type.referenceName.map(Self.jdkToKotlinTypeNames.keys.contains) == true
            else { return nil }
            var accessor = JVMForeignMethod(owner: info.name, name: field.name, descriptor: "()" + field.descriptor,
                parameters: [], result: type, isStatic: true, isInterface: info.isInterface, isAbstract: false)
            accessor.genericSignature = field.genericSignature.map { "()" + $0 }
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
    private func enumDeclaration(_ info: JVMClassInfo, name: String, visibility: String = "", indentation: String = "") -> String {
        let entries = info.fields.filter {
            $0.access & 0x4009 == 0x4009 && $0.descriptor == "L\(info.name);" && JVMProgramBuilder.isIdentifier($0.name)
        }.map { "`\($0.name)`" }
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
                if classes[name] != nil || sourceClassNames.contains(name) || info.kotlinReadOnlyCollectionSupertypes[name] != nil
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
        if name.hasPrefix("["), let element = try? JVMDescriptor.parse("()" + String(name.dropFirst())).1 { return expose(element) }
        return name == "java/lang/String" || name == "java/lang/Object" || name == "java/lang/Class"
            || name == "java/io/InputStream"
            || name == "kotlin/coroutines/Continuation" || classes[name] != nil || sourceClassNames.contains(name)
    }

    func exposeSuspendType(_ type: JVMValueType) -> Bool {
        guard let name = type.referenceName else { return true }
        if name.hasPrefix("kotlin/jvm/functions/Function") { return false }
        if name.hasPrefix("["), let element = try? JVMDescriptor.parse("()" + String(name.dropFirst())).1 {
            return exposeSuspendType(element)
        }
        return expose(type) || activeCoveredNames.contains(name) || Self.jdkToKotlinTypeNames[name] != nil
            || name == "kotlin/Unit" || name == "kotlin/Nothing"
    }

    func exposesKotlinMetadataClass(_ name: String) -> Bool {
        isCovered(name, covered: activeCoveredNames) || classes[name] != nil
    }

    // A function type marker "->" only counts at the top level of the
    // source type — `List<() -> Unit>` still carries a `List` on the JVM.
    private func sourceTypeIsTopLevelFunction(_ sourceType: String) -> Bool {
        var depth = 0
        var i = sourceType.startIndex
        while i < sourceType.endIndex {
            let c = sourceType[i]
            if c == "<" { depth += 1 }
            else if c == ">" { depth -= 1 }
            else if depth == 0, c == "-",
                    sourceType[sourceType.index(after: i)] == ">" { return true }
            i = sourceType.index(after: i)
        }
        return false
    }

    private func memberSourceName(for method: JVMForeignMethod) -> String {
        kotlinFunction(method)?.name ?? method.sourceName
    }
    private func isExposed(_ method: JVMForeignMethod) -> Bool {
        if JVMAndroidXActivityViewModel.isEntry(owner: method.owner, name: method.name, descriptor: method.descriptor) {
            return false
        }
        if method.isReifiedGlanceAction || method.isReifiedWorkBuilder || JVMAndroidXContextService.isEntry(method) { return false }
        if Self.isReifiedHiltViewModel(owner: method.owner, name: method.name, descriptor: method.descriptor) { return false }
        if method.isSynthetic, method.isStatic, method.owner == JVMMetro.facade,
           JVMMetro(rawValue: method.name) != nil { return false }
        let exposedName = memberSourceName(for: method)
        // Exclude generated static forwarders. The companion's instance method
        // can still implement a user-declared factory interface.
        if method.isStatic, method.annotations.contains(where: { $0.descriptor == JVMMetro.invoke }) { return false }
        guard method.isConstructor || JVMProgramBuilder.isIdentifier(exposedName) else { return false }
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
           let owner = declaringClass(for: method),
           let function = kotlinFunction(method) {
            let typeParameters = (kotlinMetadata(owner)?.typeParameters ?? []) + function.typeParameters
            let names = Dictionary(typeParameters.map { ($0.id, $0.name) }, uniquingKeysWith: { _, name in name })
            let sourceTypeOf = { (type: JVMKotlinType) in self.kotlinSourceType(type, parameters: names) }
            let isFunctionType = { (type: JVMKotlinType) in self.sourceTypeIsTopLevelFunction(sourceTypeOf(type)) }
            let receiverHasFunctionType = function.receiver.map(isFunctionType) == true
            let parametersHaveFunctionType = function.parameters.contains {
                isFunctionType($0.varargType ?? $0.type)
            }
            if receiverHasFunctionType || parametersHaveFunctionType || isFunctionType(function.result) {
                return true
            }
        }
        if let function = method.kotlinFunction {
            if function.valueOperatorParameterDescriptors != nil {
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
                            && sourceTypeIsTopLevelFunction(function.parameters[parameterIndex].sourceType) {
                        return type.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true
                    }
                    return exposeSuspendType(type)
                } && exposeSuspendType(suspend.result)
            }
            if method.kotlinComposeABI != nil { return hasComposeRuntime }
            guard function.parameters.count + function.leadingParameterCount
                + (function.isSuspend ? 1 : 0) == method.parameters.count
            else { return false }
            if function.receiver?.contains("->") == true || function.result.contains("->")
                || function.parameters.contains(where: { $0.sourceType.contains("->") }) { return true }
            return method.parameters.allSatisfy(exposeSuspendType) && exposeSuspendType(method.result)
        }
        if let suspend = method.kotlinSuspendFunction {
            return JVMProgramBuilder.isIdentifier(suspend.name)
                && method.sourceParameters.allSatisfy(exposeSuspendType) && exposeSuspendType(suspend.result)
        }
        if method.parameters.allSatisfy(expose), expose(method.result) { return true }
        return javaGenericTypes(method) != nil
    }
    func hasClassFile(_ name: String) -> Bool { hierarchyClasses[name] != nil }

    func hierarchyClassInfo(_ name: String) -> JVMClassInfo? { hierarchyClasses[name] }

    func metroClassInfo(_ name: String) -> JVMClassInfo? { hierarchyClasses[name] }

    var metroAnnotatedClasses: [JVMClassInfo] {
        hierarchyClasses.values.filter {
            $0.annotations.contains { JVMMetro.annotationDescriptors.contains($0.descriptor) }
        }.sorted { $0.name < $1.name }
    }

    /// Java `ConcurrentMap` is Kotlin's mutable-map surface; its JDK classes
    /// still come from classfiles, but their stubs must satisfy `MutableMap`.
    func isJavaConcurrentMapClass(_ name: String) -> Bool {
        var visited: Set<String> = []
        var pending = [name]
        while let current = pending.popLast() {
            guard visited.insert(current).inserted, let info = classes[current] else { continue }
            if current == "java/util/concurrent/ConcurrentMap"
                || info.interfaces.contains("java/util/concurrent/ConcurrentMap") {
                return true
            }
            if let superclass = info.superclass { pending.append(superclass) }
            pending.append(contentsOf: info.interfaces)
        }
        return false
    }

    private(set) var projectsCoroutineContextIsActive = false

    func metroFactoryInstance(_ factory: String) -> JVMField? {
        guard let factoryInfo = hierarchyClasses[factory],
              factoryInfo.annotations.contains(where: { $0.descriptor == JVMMetro.factory }) else { return nil }
        let name = factory + "$Impl"
        if let impl = hierarchyClasses[name], impl.flags & 1 != 0, impl.interfaces.contains(factory),
           impl.annotations.contains(where: { $0.descriptor == JVMMetro.implementation }),
           let instance = metroSingleton(in: impl, named: "INSTANCE", type: name) {
            return instance
        }
        return metroCompanionFactory(for: factoryInfo)
    }

    private func metroCompanionFactory(for factory: JVMClassInfo) -> JVMField? {
        guard let graphName = innerClassMetadata[factory.name]?.outerName,
              let graph = hierarchyClasses[graphName],
              graph.annotations.contains(where: { $0.descriptor == JVMMetro.graph }),
              let companion = hierarchyClasses[graphName + "$Companion"],
              companion.flags & 1 != 0, companion.interfaces.contains(factory.name),
              companion.methods.contains(where: { method in
                  !method.isStatic && !method.isProtected
                      && method.annotations.contains(where: { $0.descriptor == JVMMetro.invoke })
                      && factory.methods.contains(where: {
                          $0.isAbstract && $0.name == method.name && $0.descriptor == method.descriptor
                      })
              }) else { return nil }
        return metroSingleton(in: graph, named: "Companion", type: companion.name)
    }

    func metroGraphInvoker(_ graph: String) -> (JVMField, JVMForeignMethod)? {
        let companion = graph + "$Companion"
        guard let info = hierarchyClasses[graph],
              info.annotations.contains(where: { $0.descriptor == JVMMetro.graph }),
              let field = metroSingleton(in: info, named: "Companion", type: companion),
              let owner = hierarchyClasses[companion], owner.flags & 1 != 0,
              let method = owner.methods.first(where: {
                  $0.name == "invoke" && $0.descriptor == "()L" + graph + ";" && !$0.isStatic && !$0.isProtected
                      && $0.annotations.contains(where: { $0.descriptor == JVMMetro.invoke })
              }) else { return nil }
        return (field, method)
    }

    private func metroSingleton(in owner: JVMClassInfo, named name: String, type: String) -> JVMField? {
        guard let field = owner.fields.first(where: {
            $0.name == name && $0.descriptor == "L" + type + ";" && $0.isPublic && $0.isStatic
        }) else { return nil }
        return JVMField(owner: owner.name, name: name, type: .reference(type, nullable: false), access: field.access)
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
            if name.hasPrefix("["), let element = try? JVMDescriptor.parse("()" + String(name.dropFirst())).1 {
                if let primitive = Self.primitiveArrays.first(where: { $0.value == element }) { return "kotlin." + primitive.key }
                return "kotlin.Array<" + kotlinType(element) + ">"
            }
            switch name {
            case "java/lang/String": return "kotlin.String"
            case "java/lang/Object": return "kotlin.Any"
            case "kotlin/coroutines/Continuation": return "kotlin.coroutines.Continuation<*>"
            // Erased Java Class references are wildcard Class<*> in Kotlin; this keeps
            // generic Class<T> extensions usable on Java classpath receivers (KUU-4524).
            case "java/lang/Class": return "java.lang.Class<*>"
            default:
                // Mirror kotlinc's JDK->Kotlin mapped types so foreign
                // signatures render as the Kotlin declarations users expect
                // (and so lazy classpath entries don't need java.* stubs for
                // types the Kotlin standard library already covers).
                if let mapped = Self.jdkToKotlinTypeNames[name] { return mapped }
                base = Self.dottedTypeName(name)
                if let arity = classes[name]?.classTypeParameterNames.count, arity > 0 {
                    return base + "<" + Array(repeating: "*", count: arity).joined(separator: ", ") + ">"
                }
            }
            // Classfiles do not retain Kotlin nullability without metadata. Use
            // non-null source declarations as the current platform-type approximation.
            return base
        }
    }
    private func mappedJavaException(_ name: String) -> String? {
        guard name.hasPrefix("java/lang/"),
              Self.exceptionNames.contains(String(name.dropFirst("java/lang/".count))) else { return nil }
        return Self.jdkToKotlinTypeNames[name]
    }

    /// Supertype positions keep the erased JDK name: Kotlin mapped types
    /// declare property-style members that Java method stubs cannot satisfy,
    /// so `extends`/`implements` clauses must name the interface the
    /// classfile actually declares. Only `java.lang.Object`/`String` still
    /// collapse to their Kotlin aliases, and `Enum`/`Record` cannot be
    /// extended directly.
    func kotlinSupertypeName(_ name: String) -> String? {
        switch name {
        case "java/lang/Object": return "kotlin.Any"
        case "java/lang/String": return "kotlin.String"
        case "java/lang/Enum", "java/lang/Record": return nil
        default:
            // Kotlin typealiases for the Java exception family share one
            // throwable hierarchy, including imported Java subclasses.
            if let mapped = mappedJavaException(name) {
                return mapped
            }
            // Covered classes get no stub, so an erased `java.*` supertype
            // would not resolve. When the JDK->Kotlin mapped-type table names
            // a provided Kotlin counterpart (kotlin.Number, kotlin.text
            // .Appendable, ...), emit that instead; generic arguments are
            // appended by `supertypeReference`.
            if activeCoveredNames.contains(name),
               let mapped = Self.jdkToKotlinTypeNames[name] {
                return mapped.split(separator: "<").first.map(String.init) ?? mapped
            }
            return Self.dottedTypeName(name)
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

    private func supertypeReferenceUnescaped(_ name: String, child: JVMClassInfo) -> String? {
        if name == "java/util/Map", child.name == "java/util/concurrent/ConcurrentMap" {
            let arguments = child.classTypeParameterNames
            return "kotlin.collections.MutableMap<"
                + (arguments.isEmpty ? ["kotlin.Any", "kotlin.Any"] : arguments).joined(separator: ", ")
                + ">"
        }
        if let collection = child.kotlinReadOnlyCollectionSupertypes[name] { return collection }
        if name == "java/lang/Comparable", let comparable = child.kotlinComparableSupertype { return comparable }
        if let parent = classes[name],
           parent.methods.contains(where: { $0.kotlinFunction?.result.contains("->") == true })
               || inheritsKotlinProperties(name),
           let arguments = child.kotlinParameterizedSupertypes[name],
           let base = kotlinSupertypeName(name) {
            return base + "<" + arguments.joined(separator: ", ") + ">"
        }
        if name == "androidx/activity/result/contract/ActivityResultContract",
           let arguments = child.kotlinParameterizedSupertypes[name], let base = kotlinSupertypeName(name) {
            return base + "<" + arguments.map { $0 == "java.lang.Void?" ? "kotlin.Nothing?" : $0 }.joined(separator: ", ") + ">"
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

    private func javaSignatureClassBase(_ binary: String) -> String {
        switch binary {
        case "java/lang/Object": return "kotlin.Any"
        case "java/lang/String": return "kotlin.String"
        case "java/lang/Comparable": return "kotlin.Comparable"
        default:
            if let mapped = Self.jdkToKotlinTypeNames[binary] {
                return String(mapped.split(separator: "<").first.map(String.init) ?? mapped)
            }
            return Self.dottedTypeName(binary)
        }
    }

    private func javaSignatureClassIsMapped(_ binary: String) -> Bool {
        switch binary {
        case "java/lang/Object", "java/lang/String", "java/lang/Comparable": return true
        default: return Self.jdkToKotlinTypeNames[binary] != nil
        }
    }

    private func javaSignatureType(_ scalars: [Character], _ index: inout Int) -> (source: String, referencedClasses: Set<String>)? {
        guard index < scalars.count else { return nil }
        switch scalars[index] {
        case "B": index += 1; return ("kotlin.Byte", [])
        case "C": index += 1; return ("kotlin.Char", [])
        case "D": index += 1; return ("kotlin.Double", [])
        case "F": index += 1; return ("kotlin.Float", [])
        case "I": index += 1; return ("kotlin.Int", [])
        case "J": index += 1; return ("kotlin.Long", [])
        case "S": index += 1; return ("kotlin.Short", [])
        case "Z": index += 1; return ("kotlin.Boolean", [])
        case "V": index += 1; return ("kotlin.Unit", [])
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
            let primitiveArrays = [
                "kotlin.Byte": "kotlin.ByteArray",
                "kotlin.Char": "kotlin.CharArray",
                "kotlin.Double": "kotlin.DoubleArray",
                "kotlin.Float": "kotlin.FloatArray",
                "kotlin.Int": "kotlin.IntArray",
                "kotlin.Long": "kotlin.LongArray",
                "kotlin.Short": "kotlin.ShortArray",
                "kotlin.Boolean": "kotlin.BooleanArray",
            ]
            if let array = primitiveArrays[element.source] { return (array, element.referencedClasses) }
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
        var referencedClasses: Set<String> = javaSignatureClassIsMapped(binary) ? [] : [binary]
        var source = javaSignatureClassBase(binary)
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
        var index = 0
        if index < scalars.count, scalars[index] == "<" {
            var depth = 0
            while index < scalars.count {
                if scalars[index] == "<" { depth += 1 }
                else if scalars[index] == ">" {
                    depth -= 1
                    index += 1
                    if depth == 0 { break }
                    continue
                }
                index += 1
            }
            guard depth == 0 else { return [] }
        }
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
        var index = 0
        if index < scalars.count, scalars[index] == "<" {
            var depth = 0
            while index < scalars.count {
                if scalars[index] == "<" { depth += 1 }
                else if scalars[index] == ">" {
                    depth -= 1
                    index += 1
                    if depth == 0 { break }
                    continue
                }
                index += 1
            }
            guard depth == 0 else { return nil }
        }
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
            return JVMProgramBuilder.isIdentifier(name) ? name : nil
        case "L":
            return signatureClassType(scalars, &index)?.source
        default:
            return nil
        }
    }

    private func superclassReference(_ name: String, child: JVMClassInfo) -> String? {
        let workBuilder = "androidx/work/OneTimeWorkRequest$Builder"
        let workParent = "androidx/work/WorkRequest$Builder"
        let workRequest = "androidx/work/OneTimeWorkRequest"
        if name == workParent, child.name == workBuilder,
           child.genericSignature?.contains("L\(workParent)<L\(workBuilder);L\(workRequest);>;") == true {
            return Self.dottedTypeName(workParent) + "<" + Self.dottedTypeName(workBuilder)
                + ", " + Self.dottedTypeName(workRequest) + ">()"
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
                  method.result != .unit, JVMProgramBuilder.isIdentifier(method.name),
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
            if name == "java/lang/Class" { return "kotlin.reflect.KClass<*>" }
            if name.hasPrefix("[") {
                guard let element = try? JVMDescriptor.parse("()" + String(name.dropFirst())).1 else { return nil }
                if element.isNumeric || element == .boolean { return kotlinType(type) }
                guard let elementName = element.referenceName else { return nil }
                let elementType = elementName == "java/lang/Class" ? "kotlin.reflect.KClass<*>" : kotlinType(element)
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
        guard let name = type.referenceName, name.hasPrefix("["),
              let element = try? JVMDescriptor.parse("()" + String(name.dropFirst())).1
        else { return nil }
        if element.isNumeric || element == .boolean { return kotlinType(element) }
        guard let elementName = element.referenceName else { return nil }
        return elementName == "java/lang/Class" ? "kotlin.reflect.KClass<*>" : kotlinType(element)
    }

    private func annotationClassDeclaration(_ info: JVMClassInfo, short: String, visibility: String = "", indentation: String = "") -> String {
        var lines: [String] = []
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
            let name = JVMProgramBuilder.isIdentifier(element.name) ? "`\(element.name)`" : "p\(index)"
            var parameter = (element.isVararg ? "vararg val " : "val ") + name + ": " + type
            // Vararg defaults remain array literals in bytecode metadata; the
            // frontend consumes them directly, while source varargs may omit them.
            // Omitting an annotation vararg already supplies an empty array.
            if let value = element.defaultValue, let rendered = annotationValueSource(value, type: element.type),
               !element.isVararg || rendered != "[]" {                parameter += " = \(rendered)"
            }
            return parameter
        }.joined(separator: ", ")
        let declaration = visibility + "annotation class `\(short)`(" + parameters + ")"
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
            return typeName + "." + (JVMProgramBuilder.isIdentifier(name) ? name : "`\(name)`")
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
            guard let elementType = annotationArrayElementType(type) else { return nil }
            var rendered: [String] = []
            for element in elements {
                guard let source = annotationValueSource(element, type: elementType, depth: depth + 1) else { return nil }
                rendered.append(source)
            }
            return "[" + rendered.joined(separator: ", ") + "]"
        }
    }

    private func annotationArrayElementType(_ type: JVMValueType) -> JVMValueType? {
        guard let name = type.referenceName, name.hasPrefix("["),
              let element = try? JVMDescriptor.parse("()" + String(name.dropFirst())).1
        else { return nil }
        return element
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
            if name == "java/lang/Class" { return "kotlin.reflect.KClass" }
            let rendered = kotlinType(.reference(name, nullable: false))
            return rendered.split(separator: "<", maxSplits: 1).first.map(String.init) ?? rendered
        }
        if descriptor.hasPrefix("[") { return kotlinType(.reference(descriptor, nullable: false)) }
        switch descriptor {
        case "B": return "kotlin.Byte"
        case "C": return "kotlin.Char"
        case "D": return "kotlin.Double"
        case "F": return "kotlin.Float"
        case "I": return "kotlin.Int"
        case "J": return "kotlin.Long"
        case "S": return "kotlin.Short"
        case "Z": return "kotlin.Boolean"
        default: return nil
        }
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
        // The frontend's CoroutineDispatcher contract already models its
        // Java list subinterfaces (e.g. Android's ObservableList) use the
        // same List nominal as generic signatures and Kotlin source.
        covered.insert("java/util/List")
        // CoroutineContext supertypes. An erased stub cannot reconstruct
        // the key passed to AbstractCoroutineContextElement or its generic overrides.
        covered.insert("kotlinx/coroutines/CoroutineDispatcher")
        return covered
    }

    private func isCovered(_ name: String, covered: Set<String>) -> Bool {
        // The repository JVM profile does not define kotlin.uuid, so an explicit stdlib classpath must supply it.
        let providedByKotlinRuntime = name.hasPrefix("kotlin/") && !name.hasPrefix("kotlin/uuid/")
            && !requiredLazyClassNames.contains(name)
        return providedByKotlinRuntime || covered.contains(name) || sourceClassNames.contains(name)
            || name.firstIndex(of: "$").map { sourceClassNames.contains(String(name.prefix(upTo: $0))) } == true
    }

    func inject(into ctx: CompilationContext) throws {
        let covered = try coveredClassNames(in: ctx)
        activeCoveredNames = covered
        defer { overrideSignaturesByOwner.removeAll() }
        injectComposeUIContracts(into: ctx)
        injectGlanceActivityAction(into: ctx)
        injectOneTimeWorkRequestBuilder(into: ctx)
        injectContextService(into: ctx)
        injectActivityViewModel(into: ctx)
        injectHiltViewModel(into: ctx)
        let projectedComposeMethods = Set(composeStaticContracts.values.map { entry in
            entry.method.owner + "." + entry.method.name + entry.method.descriptor
        })
        if hasMetroRuntime {
            metroDeclarationsFile = ctx.sourceManager.addFile(
                path: JVMMetro.sourcePath, contents: Data(JVMMetro.source.utf8), origin: .residualStdlib
            )
        }
        let neededLazy = lazyClassNames.isEmpty ? nil : referencedLazyClasses(
            into: ctx, covered: covered, additionalRoots: requiredLazyClassNames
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
        importInheritedMembers(for: inheritedMemberTargets)
        let isContextIsActive: (JVMKotlinTopLevelProperty, JVMForeignMethod) -> Bool = { property, getter in
            property.name == "isActive" && property.receiver == "kotlin.coroutines.CoroutineContext"
                && getter.owner.hasPrefix("kotlinx/coroutines/")
                && getter.descriptor == "(Lkotlin/coroutines/CoroutineContext;)Z"
        }
        let contextIsActive = classes.values.sorted { $0.name < $1.name }.lazy
            .flatMap(\.kotlinTopLevelProperties).first { isContextIsActive($0.source, $0.getter) }
        if let (_, getter) = contextIsActive {
            let source = "package kotlinx.coroutines\nval kotlin.coroutines.CoroutineContext.isActive: Boolean get() = null!!\n"
            let file = ctx.sourceManager.addFile(path: "<kswiftk-jvm-import>/coroutine-context-is-active.kt",
                                                 contents: Data(source.utf8), origin: .residualStdlib)
            kotlinFacadeGetters[file] = [getter]
            projectsCoroutineContextIsActive = true
        }
        for info in classes.values.sorted(by: { $0.name < $1.name }) {
            guard innerClassMetadata[info.name] == nil else { continue }
            // The frontend's Kotlin/JDK mapped declarations carry generic source
            // types. Importing the same erased class again would shadow them.
            if isCovered(info.name, covered: covered) { continue }
            let isLazy = lazyClassNames.contains(info.name)
            let isComposer = hasComposeRuntime && info.name == JVMCompose.composer
            let isGenericState = info.name == Self.mutableState && composeStateFactory != nil
            if isLazy, !isComposer, neededLazy?.contains(info.name) != true { continue }
            let parts = info.name.split(separator: "/").map(String.init)
            guard let short = parts.last else { throw JVMClassReader.Invalid() }
            let package = parts.dropLast().map { "`\($0)`" }.joined(separator: ".")
            var source = package.isEmpty ? "" : "package \(package)\n"
            let own = info.methods.filter(isExposed)
            let statics = own.filter {
                $0.isStatic && !projectedComposeMethods.contains($0.owner + "." + $0.name + $0.descriptor)
            }
            let topLevelProperties = info.kotlinTopLevelProperties.filter {
                !isContextIsActive($0.source, $0.getter)
                    && !(info.name == "androidx/compose/runtime/ComposablesKt" && $0.source.name == "currentComposer")
                    && (!$0.getter.composePropertyABI(hasReceiver: $0.source.receiver != nil) || hasComposeRuntime)
                    && $0.getter.parameters.allSatisfy(exposeSuspendType) && exposeSuspendType($0.getter.result)
                    && !(info.name == "androidx/compose/runtime/ComposablesKt" && $0.source.name == "currentComposer"
                        && $0.getter.name == "getCurrentComposer" && $0.getter.descriptor == "(L\(JVMCompose.composer);I)L\(JVMCompose.composer);")
            }
            let metadata = kotlinMetadata(info)
            let typeAliases = metadata?.typeAliases ?? []
            let isFileFacade = info.isKotlinFileFacade ?? (short.hasSuffix("Kt") && !info.isAnnotation)
            if info.flags & 0x4000 != 0 {
                source += enumDeclaration(info, name: short)
            } else if isComposer {
                // The lowering uses the two group operations directly. Keep
                // Composer's implementation types out of the source closure.
                source += "interface `\(short)` {\n"
                for method in info.methods where [JVMCompose.begin, JVMCompose.end].contains(method.name) {
                    source += functionDeclaration(method) + "\n"
                }
                source += "}\n"
            } else if let primitiveState = composePrimitiveStateSource(owner: info.name, name: short) {
                source += primitiveState
            } else if isGenericState {
                source += "interface `\(short)`<T> { var value: T }\n"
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
                for method in statics {
                    if let suspend = method.kotlinSuspendFunction, method.kotlinFunction == nil {
                        source += "external " + functionDeclaration(method, asExtension: suspend.receiverIsNullable != nil) + "\n"
                        continue
                    }
                    let composeABI = method.kotlinComposeABI
                    let defaults = (composeABI?.defaults ?? 0) > 0
                        || info.isKotlinFileFacade == true && defaultArgumentMethod(for: method, in: info) != nil
                    let annotation = composeABI == nil ? "" : "@androidx.compose.runtime.Composable "
                    source += annotation + "external " + functionDeclaration(method, acceptsDefaults: defaults) + "\n"
                    // Preserve extension syntax for Java-authored facade
                    // shims, where there is no Kotlin receiver metadata.
                    if info.isKotlinFileFacade == nil, method.kotlinFunction == nil,
                       kotlinFunction(method) == nil, let receiver = method.parameters.first,
                       case .reference = receiver, receiver.referenceName?.hasPrefix("[") != true {
                        let rest = method.parameters.dropFirst().enumerated().map {
                            "p\($0.offset): " + kotlinType($0.element)
                        }.joined(separator: ", ")
                        source += "external fun \(kotlinType(receiver)).`\(method.name)`(\(rest)): \(kotlinType(method.result))\n"
                    }
                }
                for field in info.fields {
                    if let name = info.kotlinTopLevelConstants[field.name],
                       let declaration = constantFieldDeclaration(field, sourceName: name) {
                        source += declaration
                    }
                }
                for (property, getter) in topLevelProperties {
                    let receiver = property.receiver.map { kotlinKeywordEscapedType($0) + "." } ?? ""
                    let isComposable = getter.annotations.contains { $0.descriptor == "Landroidx/compose/runtime/Composable;" }
                    let isReadOnly = isComposable && getter.annotations.contains { $0.descriptor == "Landroidx/compose/runtime/ReadOnlyComposable;" }
                    let annotation = isComposable
                        ? "@androidx.compose.runtime.Composable" + (isReadOnly ? " @androidx.compose.runtime.ReadOnlyComposable" : "") + " "
                        : ""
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
                } else if info.flags & 0x4000 != 0 {
                    let entries = info.fields.compactMap { field -> String? in
                        guard field.isPublic, field.isStatic, field.isFinal,
                              field.access & 0x4000 != 0,
                              field.descriptor == "L\(info.name);",
                              JVMProgramBuilder.isIdentifier(field.name)
                        else { return nil }
                        return "`\(field.name)`"
                    }
                    let body = entries.isEmpty ? "{ }" : "{ " + entries.joined(separator: ", ") + " }"
                    source += "enum class `\(short)`\(body)\n"
                } else {
                let isNonCancellable = info.name == "kotlinx/coroutines/NonCancellable" && info.isKotlinObject
                    && info.superclass == "kotlin/coroutines/AbstractCoroutineContextElement"
                let isObjectStub = isNonCancellable || info.isKotlinObject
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
                var parents: [String] = []
                if !info.isInterface, let base = info.superclass,
                   (classes[base] != nil || coveredSourceSupertype(base) || sourceClassNames.contains(base) || mappedJavaException(base) != nil),
                   let mapped = superclassReference(base, child: info) {
                    parents.append(mapped)
                }
                parents += info.interfaces.filter {
                    classes[$0] != nil || coveredSourceSupertype($0) || sourceClassNames.contains($0)
                        || info.kotlinReadOnlyCollectionSupertypes[$0] != nil
                        || $0 == "java/lang/Comparable" && info.kotlinComparableSupertype != nil
                        || $0 == "java/util/List"
                }.compactMap { supertypeReference($0, child: info) }
                parents = uniqueSupertypes(parents)
                if !parents.isEmpty { source += " : " + parents.joined(separator: ", ") }
                let bounds = classTypeParameterBounds(info).bounds
                if !bounds.isEmpty { source += " where " + bounds.joined(separator: ", ") }
                source += " {\n"
                source += memberDeclarations(info: info, members: info.methods, allowsCompanion: !isNonCancellable, projectsKotlinObject: isObjectStub)
                for alias in typeAliases {
                    if let declaration = typeAliasDeclaration(alias, metadata: metadata) {
                        source += declaration
                    }
                }
                if info.name == Self.compositionLocal, info.kotlinMemberProperties["current"] == nil,
                   let getter = compositionLocalGetter,
                   let type = info.classTypeParameterNames.first {
                    let readonly = getter.annotations.contains {
                        $0.descriptor == "Landroidx/compose/runtime/ReadOnlyComposable;"
                    } ? " @androidx.compose.runtime.ReadOnlyComposable" : ""
                    source += "val current: `\(type)` @androidx.compose.runtime.Composable\(readonly) get() = null!!\n"
                }
                if info.name == Self.composeView, composeContentMethod != nil {
                    source += "external fun setContent(content: @androidx.compose.runtime.Composable () -> Unit): Unit\n"
                }
                source += nestedClassDeclarations(of: info.name)
                source += "}\n"
                }
            }
            let path = "<kswiftk-jvm-import>/" + info.name + ".kt"
            guard !ctx.sourceManager.containsFile(path: path) else { throw JVMClassReader.Invalid() }
            let file = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: .residualStdlib)
            sourceClasses[file] = info
            declarationFiles.insert(file)
            if info.isKotlinFileFacade == true {
                kotlinFacadeMethods[file] = statics
                if !topLevelProperties.isEmpty {
                    kotlinFacadeGetters[file] = topLevelProperties.map(\.getter)
                }
            }
        }
        if hasComposeRuntime,
           classes["androidx/compose/runtime/ComposablesKt"]?.methods.contains(where: {
               $0.name == "getCurrentComposer" && $0.isStatic
                   && $0.descriptor == "(L\(JVMCompose.composer);I)L\(JVMCompose.composer);"
           }) == true {
            let source = """
                package androidx.compose.runtime
                val currentComposer: Composer get() = null!!
                """
            _ = ctx.sourceManager.addFile(path: Self.composeIntrinsicPath, contents: Data(source.utf8), origin: .residualStdlib)
        }
    }

    /// Whether the classfile hierarchy reaches `java.util.Collection` or
    /// `java.util.Map`, the contracts Kotlin exposes with a `size` property.
    func isJavaCollectionOrMapClass(_ name: String) -> Bool {
        var visited: Set<String> = []
        var stack = [name]
        while let current = stack.popLast() {
            if current == "java/util/Collection" || current == "java/util/Map" { return true }
            guard visited.insert(current).inserted, let info = hierarchyClasses[current] else { continue }
            if let superclass = info.superclass { stack.append(superclass) }
            stack.append(contentsOf: info.interfaces)
        }
        return false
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
        let statics = own.filter { $0.isStatic && $0.kotlinFunction?.valueOperatorParameterDescriptors == nil }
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
        /// setter `setX`; `isX()` -> boolean property `isX` with setter `setX`.
        func propertyShape(_ method: JVMForeignMethod) -> (name: String, setterName: String?)? {
            guard method.kotlinSuspendFunction == nil, method.genericResultParameter == nil else { return nil }
            if isJavaConcurrentMapClass(info.name) {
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
            if method.name.hasPrefix("is"), method.name.dropFirst(2).first?.isUppercase == true, method.result == .boolean {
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
        var pairedGetters: Set<String> = []
        for getter in own where !getter.isConstructor && !getter.isStatic
            && getter.parameters.isEmpty {
            guard let setterName = propertyShape(getter)?.setterName else { continue }
            if own.contains(where: {
                matchesSetter($0, name: setterName, type: kotlinType(getter.result))
            }) {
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
                && JVMProgramBuilder.isIdentifier(method.name) {
                guard let shape = propertyShape(method) else { continue }
                let isVar = shape.setterName.map { setterName in
                    iinfo.methods.contains {
                        matchesSetter($0, name: setterName, type: kotlinType(method.result))
                    }
                } ?? false
                if var existing = requiredProps[shape.name] {
                    existing.isVar = existing.isVar || isVar
                    requiredProps[shape.name] = existing
                } else {
                    requiredProps[shape.name] = PropertyRequirement(type: kotlinType(method.result), isVar: isVar)
                }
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
        let instanceFields = info.fields.compactMap { field -> (JVMForeignField, JVMValueType)? in
            guard info.isRuntimeInstanceField(field), JVMProgramBuilder.isIdentifier(field.name),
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
        for method in own where method.kotlinFunction?.valueOperatorParameterDescriptors != nil {
            if info.kotlinComparableSupertype != nil, method.sourceName == "compareTo" {
                source += "override "
            }
            source += "external " + functionDeclaration(method) + "\n"
        }
        let composeContent = info.name == Self.composeView ? composeContentMethod : nil
        for method in own where !method.isConstructor && !method.isStatic && !isKotlinPropertyAccessor(method) {
            if let composeContent, memberKey(method) == memberKey(composeContent) { continue }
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
            if !overrides, method.kotlinFunction?.result.contains("->") == true,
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
            let composeABI = method.kotlinComposeABI
            if composeABI != nil {
                source += "@androidx.compose.runtime.Composable "
                if method.annotations.contains(where: { $0.descriptor == "Landroidx/compose/runtime/ReadOnlyComposable;" }) {
                    source += "@androidx.compose.runtime.ReadOnlyComposable "
                }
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
                      isJavaConcurrentMapClass(info.name), method.name == "get",
                      method.sourceParameters.count == 1,
                      method.descriptor == "(Ljava/lang/Object;)Ljava/lang/Object;" else { return nil }
                let value = info.classTypeParameterNames.count > 1 ? info.classTypeParameterNames[1] : "kotlin.Any"
                return value + "?"
            }()
            source += functionDeclaration(
                method,
                acceptsDefaults: !usesErasedOverride
                    && ((composeABI?.defaults ?? 0) > 0 || defaultArgumentMethod(for: method, in: info) != nil),
                usesKotlinMetadata: usesKotlinMetadata,
                forcedResult: javaTypeParameterResult
            )
            let hasKotlinDefaultBody = kotlinFunction(method)?.isAbstract == false
            if info.isInterface, !method.isAbstract || hasKotlinDefaultBody {
                source += method.sourceResult == .unit ? " {}" : " = null!!"
                // A default method with a primitive result still has a
                // Nothing-typed stub body; it is never emitted or executed.
            }
            source += "\n"
        }
        for getter in own where !getter.isConstructor && !getter.isStatic && getter.parameters.isEmpty {
            guard let shape = propertyShape(getter) else { continue }
            let kotlinProperty = kotlinProperties.first { $0.getter == getter.name }
            let propertyName = shape.name
            guard JVMProgramBuilder.isIdentifier(propertyName),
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
                own.contains { method in
                    matchesSetter(method, name: name, type: erasedType)
                        && javaGenericTypes(method)?.parameters.first == genericType
                }
            } == true
            let canUseGenericType = !overridesParent(getter, in: info)
                && (hasGenericSetter || !pairedGetters.contains(memberKey(getter))
                    && shape.setterName.map({ !ancestorHasSetter($0, type: erasedType) }) != false
                    && requiredProps[propertyName]?.isVar != true)
            var propertyType = canUseGenericType ? genericType ?? erasedType : erasedType
            if isJavaConcurrentMapClass(info.name) {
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
            let isConcurrentMapView = isJavaConcurrentMapClass(info.name)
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
                    own.first(where: { matchesSetter($0, name: setterName, type: propertyType) })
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
            let composable = getter.composePropertyABI(hasReceiver: false)
            let annotations = composable ? " @androidx.compose.runtime.Composable" : ""
            let readonly = composable && getter.annotations.contains {
                $0.descriptor == "Landroidx/compose/runtime/ReadOnlyComposable;"
            } ? " @androidx.compose.runtime.ReadOnlyComposable" : ""
            let isMutable = property.isVar && (property.setter != nil || property.hiddenSetter != nil)
                || property.getter.isAccessorlessField && info.kotlinFieldProperties[name]?.isVar == true
            source += (isMutable ? "var" : "val") + " `\(name)`: \(kotlinKeywordEscapedType(property.sourceType))"
            if !info.isInterface || composable {
                source += "\(annotations)\(readonly) get() = null!!"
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
            var accessor = JVMForeignMethod(owner: info.name, name: field.name, descriptor: "()" + field.descriptor,
                parameters: [], result: type, isStatic: true, isInterface: info.isInterface, isAbstract: false)
            accessor.genericSignature = field.genericSignature.map { "()" + $0 }
            let sourceType = javaGenericTypes(accessor)?.result ?? kotlinType(type)
            return "\(keyword) `\(field.name)`: \(sourceType) get() = null!!\(setter)\n"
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
            for (name, property) in info.kotlinStaticProperties.sorted(by: { $0.key < $1.key })
                where isExposed(property.getter) {
                let type = kotlinType(property.getter.result) + (property.isNullable ? "?" : "")
                source += "val `\(name)`: \(type) get() = null!!\n"
            }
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
            for (name, property) in info.kotlinStaticProperties.sorted(by: { $0.key < $1.key })
                where isExposed(property.getter) {
                let type = kotlinType(property.getter.result) + (property.isNullable ? "?" : "")
                source += "val `\(name)`: \(type) get() = null!!\n"
            }
            for method in statics {
                source += "external " + functionDeclaration(method) + "\n"
            }
        }
        return source
    }

    private func constantFieldDeclaration(_ field: JVMForeignField, sourceName: String) -> String? {
        guard field.isStatic, field.isFinal, field.isPublic,
              let constant = field.constantValue, JVMProgramBuilder.isIdentifier(sourceName),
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
        guard info.isRuntimeStaticField(field), JVMProgramBuilder.isIdentifier(field.name),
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

    /// JDK binary names that Kotlin maps onto standard-library declarations,
    /// matching kotlinc's mapped types (java.util.List <-> kotlin.collections.List
    /// etc.). Generic targets use star projections because classfiles carry no
    /// type arguments. Only types whose Kotlin counterpart is provided by the
    /// frontend's stdlib catalog belong here.
    private static let jdkToKotlinTypeNames: [String: String] = [
        "java/lang/CharSequence": "kotlin.CharSequence",
        "java/lang/Comparable": "kotlin.Comparable<*>",
        "java/lang/Cloneable": "kotlin.Cloneable",
        "java/lang/Throwable": "kotlin.Throwable",
        "java/lang/Exception": "kotlin.Exception",
        "java/lang/RuntimeException": "kotlin.RuntimeException",
        "java/lang/Error": "kotlin.Error",
        "java/lang/AssertionError": "kotlin.AssertionError",
        "java/lang/Integer": "kotlin.Int",
        "java/lang/Long": "kotlin.Long",
        "java/lang/Double": "kotlin.Double",
        "java/lang/Float": "kotlin.Float",
        "java/lang/Boolean": "kotlin.Boolean",
        "java/lang/Byte": "kotlin.Byte",
        "java/lang/Short": "kotlin.Short",
        "java/lang/Character": "kotlin.Char",
        "java/lang/Number": "kotlin.Number",
        "java/lang/StringBuilder": "kotlin.text.StringBuilder",
        "java/lang/Appendable": "kotlin.text.Appendable",
        "java/lang/Deprecated": "kotlin.Deprecated",
        "java/lang/Enum": "kotlin.Enum<*>",
        "java/lang/Iterable": "kotlin.collections.Iterable<*>",
        "java/util/Iterator": "kotlin.collections.Iterator<*>",
        "java/util/Collection": "kotlin.collections.Collection<*>",
        "java/util/List": "kotlin.collections.List<*>",
        "java/util/Set": "kotlin.collections.Set<*>",
        "java/util/Map": "kotlin.collections.Map<*, *>",
        "java/util/ListIterator": "kotlin.collections.ListIterator<*>",
        "java/util/Map$Entry": "kotlin.collections.Map.Entry<*, *>",
        // SequencedCollection.reversed() covariantly returns List while its
        // own signature erases to SequencedCollection; mapping the erased
        // name to Collection keeps the stub override return-compatible.
        "java/util/SequencedCollection": "kotlin.collections.Collection<*>",
        "java/util/SequencedSet": "kotlin.collections.Set<*>",
    ]

    /// java.* classpath entries that the frontend already provides through
    /// synthetic HeaderHelpers declarations rather than bundled sources, so
    /// `nominalNames` cannot see them. Injecting stubs for these would
    /// redeclare the same nominal and fail semantic analysis.
    private static let syntheticJavaNames: Set<String> = [
        // java.io stream/file surface synthesized for kotlin.io interop
        // (HeaderHelpers+SyntheticJavaIOStreamStubs).
        "java/io/Closeable", "java/io/File", "java/io/InputStream",
        "java/io/OutputStream", "java/io/ByteArrayInputStream",
        "java/io/ByteArrayOutputStream", "java/io/BufferedInputStream",
        "java/io/BufferedReader", "java/io/BufferedWriter",
        "java/io/Reader", "java/io/SequenceInputStream", "java/io/Writer",
        // java.lang compatibility anchors.
        "java/lang/AutoCloseable", "java/lang/ClassLoader",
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
        into ctx: CompilationContext, covered: Set<String>, additionalRoots: Set<String>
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
                if let info = classes[name], info.isKotlinFileFacade ?? (short.hasSuffix("Kt") && !info.isAnnotation) {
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
        func identifierMatches(_ filePackage: String?, identifiers: Set<String>, packages: Set<String>, includeCallables: Bool) {
            var lookupPackages = packages
            if let filePackage { lookupPackages.insert(filePackage) }
            for package in lookupPackages {
                for entry in lazyTopLevelByPackage[package] ?? [] where identifiers.contains(entry.short) {
                    matched.insert(entry.name)
                }
                if includeCallables {
                    for entry in lazyCallablesByPackage[package] ?? [] where identifiers.contains(entry.short) {
                        matched.insert(entry.name)
                    }
                }
            }
            if let filePackage {
                for entry in lazyTopLevelFunctionsByPackage[filePackage] ?? [] where identifiers.contains(entry.member) {
                    matched.insert(entry.name)
                }
            }
            for package in packages {
                for entry in lazyTopLevelFunctionsByPackage[package] ?? [] where identifiers.contains(entry.member) {
                    matched.insert(entry.name)
                }
            }
        }

        for file in ctx.sourceManager.fileIDs() {
            let origin = ctx.sourceManager.origin(of: file)
            guard origin == .residualStdlib
                || (origin == .user && !ctx.sourceManager.path(of: file).hasPrefix("<kswiftk-jvm>/"))
            else { continue }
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
                if composeStaticContracts[file] == nil { continue }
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
            identifierMatches(filePackage, identifiers: identifiers, packages: starPackages, includeCallables: true)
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
        func processEdges(_ name: String) {
            guard edgeProcessed.insert(name).inserted, let info = classes[name] else { return }
            if info.isAnnotation && info.methods.allSatisfy(\.isStatic) || hasComposeRuntime && name == JVMCompose.composer { return }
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
                        markSourceTypes([type.replacingOccurrences(of: "`", with: "")])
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
                guard let type = try? JVMDescriptor.parse("()" + field.descriptor).1,
                      expose(type)
                else { continue }
                for ref in signatureNames(type)
                where lazyClassNames.contains(ref) && isInjected(ref) {
                    markNeeded(ref)
                }
                if let signature = field.genericSignature {
                    var accessor = JVMForeignMethod(owner: info.name, name: field.name, descriptor: "()" + field.descriptor,
                                                    parameters: [], result: type, isStatic: field.isStatic,
                                                    isInterface: info.isInterface, isAbstract: false)
                    accessor.genericSignature = "()" + signature
                    for name in javaGenericTypes(accessor)?.referencedClasses ?? [] { markNeeded(name) }
                }
            }
            // Nested classes are emitted inside their owner's stub but are
            // not worklist items themselves; their signature types still
            // need to join the closure.
            for entry in innerClassesByOwner[name] ?? [] {
                if classes[entry.name] != nil { processEdges(entry.name) }
            }
        }
        // Every eagerly injected class can reference lazy types in its own
        // emitted signatures, so their edges seed the closure as well.
        for name in classes.keys where !lazyClassNames.contains(name) && isInjected(name) {
            processEdges(name)
        }
        while let name = queue.popLast() { processEdges(name) }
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
        guard let function = method.kotlinFunction, !function.isSuspend,
              function.contextParameters.isEmpty,
              function.parameters.contains(where: \.hasDefaultValue),
              method.parameters.count == function.parameters.count + function.leadingParameterCount
        else { return nil }
        let masks = String(repeating: "I", count: (function.parameters.count + 31) / 32)
        let dispatch = method.isStatic ? "" : "L\(info.name);"
        let descriptor = "(" + dispatch + method.parameters.map(\.descriptor).joined() + masks
            + "Ljava/lang/Object;)" + method.result.descriptor
        return info.defaultArgumentMethods.first {
            $0.isStatic && $0.name == method.name + "$default" && $0.descriptor == descriptor
        }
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
              let parsed = Self.signatureTypeVariables(method.genericSignature, parameterCount: method.parameters.count)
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

    private static func signatureTypeVariables(
        _ signature: String?, parameterCount: Int
    ) -> (parameters: [Int: String], result: String?)? {
        guard let signature, !signature.hasPrefix("<"),
              let open = signature.firstIndex(of: "("),
              let close = signature[open...].firstIndex(of: ")")
        else { return nil }
        var parameters: [Int: String] = [:]
        var rest = signature[signature.index(after: open)..<close]
        var position = 0
        while !rest.isEmpty {
            guard position < parameterCount,
                  let (variable, remaining) = skipSignatureType(rest)
            else { return nil }
            if let variable { parameters[position] = variable }
            rest = remaining
            position += 1
        }
        guard position == parameterCount,
              let (resultVariable, _) = skipSignatureType(signature[signature.index(after: close)...])
        else { return nil }
        return (parameters, resultVariable)
    }

    /// Skips one JVM signature type, returning the name when it is exactly a
    /// type variable (`TName;`).
    private static func skipSignatureType(_ type: Substring) -> (variable: String?, rest: Substring)? {
        guard let first = type.first else { return nil }
        switch first {
        case "T":
            guard let end = type.dropFirst().firstIndex(of: ";") else { return nil }
            return (String(type.dropFirst()[..<end]), type[type.index(after: end)...])
        case "L":
            var depth = 0
            var index = type.startIndex
            while index < type.endIndex {
                let char = type[index]
                if char == "<" { depth += 1 }
                else if char == ">" { depth -= 1 }
                else if char == ";" && depth == 0 {
                    return (nil, type[type.index(after: index)...])
                }
                index = type.index(after: index)
            }
            return nil
        case "[":
            guard let skipped = skipSignatureType(type.dropFirst()) else { return nil }
            return (nil, skipped.rest)
        case "B", "C", "D", "F", "I", "J", "S", "Z", "V":
            return (nil, type.dropFirst())
        default:
            return nil
        }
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
            let name = parameter.name.flatMap { JVMProgramBuilder.isIdentifier($0) ? $0 : nil } ?? "context\(index)"
            return "`\(name)`: " + kotlinKeywordEscapedType(parameter.sourceType)
        }
        let prefix = asFacadeMember || context.isEmpty ? "" : "context(" + context.joined(separator: ", ") + ") "
        let receiverParameter = asFacadeMember ? context + (function.receiver.map { ["p\(context.count): " + kotlinKeywordEscapedType($0)] } ?? []) : []
        let parameters = receiverParameter + function.parameters.enumerated().map { index, parameter in
            let fallback = "p\(index + receiverParameter.count)"
            let name = receiverParameter.isEmpty ? parameter.name.map { JVMProgramBuilder.isIdentifier($0) ? "`\($0)`" : fallback } ?? fallback : fallback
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
            receiver = (sourceTypeIsTopLevelFunction(receiverType) ? "(\(receiverType))" : receiverType) + "."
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

    private func typeAliasExpandedSource(_ alias: JVMKotlinTypeAliasInfo, metadata: JVMKotlinClassMetadata?) -> String? {
        guard let expanded = alias.expandedType ?? alias.underlyingType else { return nil }
        let typeParameters = (metadata?.typeParameters ?? []) + alias.typeParameters
        let names = Dictionary(typeParameters.map { ($0.id, $0.name) }, uniquingKeysWith: { _, name in name })
        return kotlinSourceType(expanded, parameters: names)
    }

    private func typeAliasDeclaration(_ alias: JVMKotlinTypeAliasInfo, metadata: JVMKotlinClassMetadata?) -> String? {
        guard alias.isPublic || (alias.isProtected && metadata?.isPackage == false),
              let expanded = typeAliasExpandedSource(alias, metadata: metadata) else { return nil }
        let parameters = alias.typeParameters.map { parameter in
            let typeParameters = (metadata?.typeParameters ?? []) + alias.typeParameters
            let names = Dictionary(typeParameters.map { ($0.id, $0.name) }, uniquingKeysWith: { _, name in name })
            let bound = parameter.bounds.first.map { ": " + kotlinSourceType($0, parameters: names) } ?? ""
            return "`\(parameter.name)`" + bound
        }.joined(separator: ", ")
        let visibility = alias.isProtected && metadata?.isPackage == false ? "protected " : ""
        return visibility + "typealias `\(alias.name)`" + (parameters.isEmpty ? "" : "<\(parameters)>")
            + " = " + expanded + "\n"
    }

    private func parameters(_ method: JVMForeignMethod, droppingReceiver: Bool = false, javaTypes: [String]? = nil, classTypeVariables: (parameters: [Int: String], result: String?)? = nil) -> String {
        let suspend = method.kotlinSuspendFunction
        let types = method.sourceParameters.dropFirst(droppingReceiver ? 1 : 0)
        let receiverInParameters = suspend?.receiverIsNullable != nil && !droppingReceiver
        let names = suspend?.parameters.compactMap(\.name) ?? []
        let useNames = names.count == suspend?.parameters.count && names.allSatisfy(JVMProgramBuilder.isIdentifier)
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
            } else if isVararg, let name = parameter.referenceName, name.hasPrefix("["),
               let element = try? JVMDescriptor.parse("()" + String(name.dropFirst())).1 {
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

    private func platformType(_ type: TypeID, array: SymbolID?, types: TypeSystem, includingArrayElements: Bool = false) -> TypeID {
        switch types.kind(of: type) {
        case let .classType(nominal) where includingArrayElements && nominal.classSymbol == array:
            let arguments = nominal.args.map { argument in
                argument.mapTypes { platformType($0, array: array, types: types, includingArrayElements: true) }
            }
            return types.make(.classType(ClassType(
                classSymbol: nominal.classSymbol, args: arguments, nullability: .platformType
            )))
        case .classType, .stringStruct, .any, .typeParam:
            return types.withNullability(.platformType, for: type)
        default: return type
        }
    }

    private func bindMethod(_ symbol: SemanticSymbol, in ctx: CompilationContext, sema: SemaModule) throws {
        let array = sema.symbols.lookup(fqName: ["kotlin", "Array"].map(ctx.interner.intern))
        guard let site = symbol.declSite, symbol.kind == .function || symbol.kind == .constructor,
              let signature = sema.symbols.functionSignatureIfKnown(for: symbol.id) else { return }
        let name = symbol.kind == .constructor ? "<init>" : ctx.interner.resolve(symbol.name)
        if let contract = composeStaticContracts[site.start.file], symbol.kind == .function {
            methods[symbol.id] = contract.method
            importedComposeCalls[symbol.id] = contract.composable
            if contract.composable?.hasExtensionReceiver == true { extensionSymbols.insert(symbol.id) }
            return
        }
        if name == "setContent", sourceClasses[site.start.file]?.name == Self.composeView,
           let method = composeContentMethod {
            methods[symbol.id] = method
            composeContentSymbols.insert(symbol.id)
            return
        }
        let parent = sema.symbols.parentSymbol(for: symbol.id).flatMap(sema.symbols.symbol)
        let sourceClass = sourceClasses[site.start.file]
        let topLevel = sourceClass.flatMap { _ in topLevelFunction(at: site, in: ctx) }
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
            importedDefaultMethods[symbol.id] = defaultArgumentMethod(for: method, in: info)
            if hasComposableLambdaFactory, let function = method.kotlinFunction {
                importedComposableParameters[symbol.id] = function.composableParameters
            }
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
            if case .typeParam = sema.types.kind(of: type) { component = Self.boxed(mapped) }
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
        let stubCallbacks = hasComposableLambdaFactory ? composableStubParameters(at: site, in: ctx) : []
        if !staticMember {
            let composeMethods = candidates.filter {
                !$0.isStatic && $0.sourceName == name && $0.kotlinComposeABI != nil
                    && $0.kotlinFunction?.parameters.map(\.name) == names
                    && matchesComposeMemberStub(
                        $0, sourceName: name, sourceTypes: signature.parameterTypes,
                        composableParameters: stubCallbacks, sema: sema, ctx: ctx
                    )
                    && zip($0.parameters, descriptorTypes).allSatisfy { $0.descriptor == $1.descriptor
                        || $0.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true
                            && $1.referenceName?.hasPrefix("kotlin/jvm/functions/Function") == true }
            }
            if composeMethods.count == 1, let method = composeMethods.first {
                methods[symbol.id] = method
                if hasComposableLambdaFactory, let function = method.kotlinFunction {
                    importedComposableParameters[symbol.id] = function.composableParameters
                }
                return
            }
            let callbackMembers = stubCallbacks.isEmpty ? [] : candidates.filter {
                let function = kotlinFunction($0)
                let matchesLoweredCallbacks = function?.receiver != nil
                    || composeCallbackParameters($0, descriptorTypes: descriptorTypes) == stubCallbacks
                return $0.sourceName == name && $0.kotlinFunction?.composableParameters == stubCallbacks
                    && matchesLoweredCallbacks
                    && $0.matchesComposeCallbackMember(parameters: descriptorTypes, names: names)
                    && matchesComposableCallbackTypes(
                        $0, sourceTypes: signature.parameterTypes, callbackParameters: stubCallbacks, sema: sema, ctx: ctx
                    )
            }
            if callbackMembers.count == 1, let method = callbackMembers.first {
                methods[symbol.id] = method
                importedComposableParameters[symbol.id] = method.kotlinFunction?.composableParameters ?? []
                if signature.valueParameterHasDefaultValues.contains(true) {
                    importedDefaultMethods[symbol.id] = defaultArgumentMethod(for: method, in: classes[method.owner] ?? info)
                }
                return
            }
        }
        guard let method = candidates.first(where: {
            let callbackParameters = composeCallbackParameters($0, descriptorTypes: descriptorTypes)
            let declaredCallbacks = callbackParameters ?? $0.kotlinFunction?.composableParameters ?? []
            let callbackTypesMatch = stubCallbacks.isEmpty || matchesComposableCallbackTypes(
                $0, sourceTypes: signature.parameterTypes, callbackParameters: stubCallbacks, sema: sema, ctx: ctx
            )
            return $0.kotlinFunction?.mangledMemberParameterDescriptors == nil
                && declaredCallbacks == stubCallbacks && callbackTypesMatch
                && memberSourceName(for: $0) == name && ($0.kotlinSuspendFunction != nil) == signature.isSuspend
                && ($0.descriptor.hasPrefix(descriptor)
                    || isComposeMemberCall($0, descriptorTypes: descriptorTypes)
                    || callbackParameters == stubCallbacks && !stubCallbacks.isEmpty
                    || $0.matchesComposeCallbackMember(parameters: descriptorTypes, names: names))
                && ($0.isStatic == staticMember || info.isKotlinObject)
        }) else { return }
        if isComposeMemberCall(method, descriptorTypes: descriptorTypes) {
            importedComposableSymbols.insert(symbol.id)
        } else if let callbacks = composeCallbackParameters(method, descriptorTypes: descriptorTypes) {
            importedComposableParameters[symbol.id] = callbacks
        }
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
        // Keep the authored Kotlin types on the declaration of this JVM
        // stdlib base so imported methods can satisfy Kotlin List members.
        if ctx.sourceManager.path(of: site.start.file) != "<kswiftk-jvm>/abstractList.kt" {
            let returnType = method.isConstructor ? signature.returnType : platformType(signature.returnType, array: array, types: sema.types, includingArrayElements: info.isKotlinFileFacade == nil)
            sema.symbols.setFunctionSignature(FunctionSignature(
                receiverType: signature.receiverType.map { platformType($0, array: array, types: sema.types) },
                contextReceiverTypes: signature.contextReceiverTypes, contextParameterSymbols: signature.contextParameterSymbols,
                contextParameterTypes: signature.contextParameterTypes, parameterTypes: signature.parameterTypes.map { type in
                    method.kotlinFunction != nil && sema.types.nullability(of: type) == .nullable
                        ? type : platformType(type, array: array, types: sema.types, includingArrayElements: info.isKotlinFileFacade == nil)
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
        let foreignFiles = Set(sourceClasses.keys.filter {
            ctx.sourceManager.path(of: $0).hasPrefix("<kswiftk-jvm-import>/")
        })
        classpathStubFiles = foreignFiles
        facadeMethodsByRange = [:]
        importedComposableSymbols = []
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
    private func composableStubParameters(at site: SourceRange, in ctx: CompilationContext) -> Set<Int> {
        guard let ast = ctx.ast, let file = ast.file(for: site.start.file) else { return [] }
        func function(in declarations: [DeclID]) -> FunDecl? {
            for declaration in declarations {
                switch ast.arena.decl(declaration) {
                case let .funDecl(function) where function.range == site:
                    return function
                case let .classDecl(owner):
                    let children = owner.memberFunctions + owner.nestedClasses + owner.nestedObjects
                    if let found = function(in: children + [owner.companionObject].compactMap { $0 }) { return found }
                case let .interfaceDecl(owner):
                    let children = owner.memberFunctions + owner.nestedClasses + owner.nestedObjects
                    if let found = function(in: children + [owner.companionObject].compactMap { $0 }) { return found }
                case let .objectDecl(owner):
                    if let found = function(in: owner.memberFunctions + owner.nestedClasses + owner.nestedObjects) { return found }
                default:
                    continue
                }
            }
            return nil
        }
        guard let stub = function(in: file.topLevelDecls) else { return [] }
        return Set(stub.valueParams.indices.filter { index in
            stub.valueParams[index].type.map { type in
                ComposePlugin.typeRefHasAnnotation(type, arena: ast.arena) {
                    ComposePlugin.isComposableAnnotation($0.name, allowShort: true)
                }
            } ?? false
        })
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
                    ? upper : boxed(upper)
                if parameter.nullability == .nullable, let name = erased.referenceName { return .reference(name, nullable: true) }
                return erased
            }
            return .reference("java/lang/Object", nullable: true)
        case let .primitive(p, n) where n != .nonNull:
            if let name = JVMValueType.primitive(p).unsignedName { return .reference(name, nullable: true) }
            guard let wrapper = wrappers[p.kotlinName] else { throw JVMFrontendError(message: "Unsupported boxed JVM primitive.") }
            return .reference("java/lang/" + wrapper, nullable: true, platform: n == .platformType)
        case let .classType(type):
            guard let symbol = sema.symbols.symbol(type.classSymbol) else { throw JVMClassReader.Invalid() }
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
            if name == "kotlin/Result" { return ctx.options.stdlibOnly ? .reference(name, nullable: type.nullability != .nonNull) : .reference("java/lang/Object", nullable: true) }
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
    func withOwner(_ owner: String) -> JVMForeignMethod {
        var method = JVMForeignMethod(
            owner: owner, name: name, descriptor: descriptor, parameters: parameters, result: result,
            isStatic: isStatic, isInterface: isInterface, isAbstract: isAbstract,
            isFinal: isFinal, isSpecial: isSpecial, isVarargs: isVarargs, isSuspend: isSuspend,
            isProtected: isProtected
        )
        method.isPackagePrivate = isPackagePrivate
        method.isSynthetic = isSynthetic
        method.annotations = annotations
        method.annotationDefault = annotationDefault
        method.parameterAnnotations = parameterAnnotations
        method.kotlinSuspendFunction = kotlinSuspendFunction
        method.genericResultParameter = genericResultParameter
        method.genericSignature = genericSignature
        method.kotlinOwnerResultParameter = kotlinOwnerResultParameter
        method.kotlinConstructorParameterNames = kotlinConstructorParameterNames
        method.kotlinConstructorParameterSourceTypes = kotlinConstructorParameterSourceTypes
        method.kotlinCollisionSourceName = kotlinCollisionSourceName
        method.kotlinFunction = kotlinFunction
        method.reifiedBody = reifiedBody
        return method
    }

    var sourceName: String { kotlinFunction?.name ?? kotlinSuspendFunction?.name ?? kotlinCollisionSourceName ?? name }
    var sourceResult: JVMValueType { kotlinSuspendFunction?.result ?? result }
    var sourceParameters: [JVMValueType] {
        kotlinSuspendFunction == nil ? parameters : Array(parameters.dropLast())
    }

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

extension JVMClassInfo: @unchecked Sendable {}
