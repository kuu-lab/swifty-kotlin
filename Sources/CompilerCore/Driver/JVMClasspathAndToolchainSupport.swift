#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

private let continuationType = JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)
private let coroutineObject = JVMValueType.reference("java/lang/Object", nullable: true)

extension JVMFunctionReference {
    public var suspendABI: JVMFunctionReference {
        JVMFunctionReference(name: name, parameters: Array(parameters.dropLast(suspendDefaultMasks == 0 ? 0 : suspendDefaultMasks + 1)) + [continuationType] + (suspendDefaultMasks == 0 ? [] : Array(parameters.suffix(suspendDefaultMasks + 1))), result: coroutineObject, owner: owner, ownerIsInterface: ownerIsInterface)
    }
}

extension JVMForeignMethod {
    public var suspendABI: JVMForeignMethod {
        // FunctionN erases every argument, including its continuation, to Object.
        let continuation = owner.hasPrefix("kotlin/jvm/functions/Function") && name == "invoke" ? coroutineObject : continuationType
        var method = JVMForeignMethod(owner: owner, name: name, descriptor: "(" + (parameters + [continuation]).map(\.descriptor).joined() + ")Ljava/lang/Object;", parameters: parameters + [continuation], result: coroutineObject, isStatic: isStatic, isInterface: isInterface, isAbstract: isAbstract)
        method.isSpecial = isSpecial
        return method
    }
}

final class JVMClasspathArchiveCache: @unchecked Sendable {
    static let shared = JVMClasspathArchiveCache()

    private struct Entry {
        let path: String
        let data: Data
        let classes: [JVMClassInfo]
    }

    private static let maximumBytes = 64 * 1024 * 1024
    private static let maximumClasses = 32_768
    private static let maximumEntries = 8

    private let lock = NSLock()
    private var entries: [Entry] = []

    func load(path: String, data: Data, decode: () throws -> [JVMClassInfo]) rethrows -> [JVMClassInfo] {
        guard data.count <= Self.maximumBytes else { return try decode() }
        let cached = lock.withLock { () -> [JVMClassInfo]? in
            guard let index = entries.firstIndex(where: { $0.path == path && $0.data == data }) else { return nil }
            let entry = entries.remove(at: index)
            entries.append(entry)
            return entry.classes
        }
        if let cached { return cached }

        let classes = try decode()
        if classes.count <= Self.maximumClasses {
            lock.withLock {
                entries.removeAll { $0.path == path }
                entries.append(Entry(path: path, data: data, classes: classes))
                var bytes = entries.reduce(0) { $0 + $1.data.count }
                var classCount = entries.reduce(0) { $0 + $1.classes.count }
                while bytes > Self.maximumBytes || classCount > Self.maximumClasses || entries.count > Self.maximumEntries {
                    let removed = entries.removeFirst()
                    bytes -= removed.data.count
                    classCount -= removed.classes.count
                }
            }
        }
        return classes
    }
}

extension JVMFunctionBuilder {
    private enum ContextArgumentCandidate {
        case value(JVMValue)
        case local(Local)
    }

    func contextArgument(_ type: TypeID, symbol: SymbolID?, at id: ExprID) throws -> JVMValue {
        let types = program.sema.types
        var requested: TypeID?
        let resolution: LeanParser.JVMContextResolution<ContextArgumentCandidate> = LeanParser.resolveJVMContextArgument(
            hasBoundSymbol: symbol != nil,
            scopeCount: scopes.count,
            implicitCount: contextArguments.count
        ) { query in
            switch query {
            case .boundReceiver:
                return symbol.flatMap { self.contextualReceivers[$0] }.map(ContextArgumentCandidate.value)
            case let .local(scope):
                return self.scopes[scope].values.first { $0.symbol == symbol }.map(ContextArgumentCandidate.local)
            case let .implicit(index):
                let target = requested ?? self.program.specialized(type)
                requested = target
                let argument = self.contextArguments[index]
                return types.isSubtype(argument.type, target) ? .value(argument.value) : nil
            }
        }
        switch resolution {
        case let .found(.value(value)): return value
        case let .found(.local(local)): return try readLocal(local)
        case .missing: throw fail("Missing JVM context argument.", id)
        case .unavailable: throw fail("Lean JVM context argument resolution failed.", id)
        }
    }

    func importedContextArguments(_ binding: CallBinding?, method: JVMForeignMethod, id: ExprID) throws -> [JVMValue] {
        guard let function = method.kotlinFunction, !function.contextParameters.isEmpty else { return [] }
        guard let binding, let signature = program.sema.symbols.functionSignature(for: binding.chosenCallee) else {
            throw fail("Imported JVM context functions require implicit context arguments.", id)
        }
        let mode = LeanParser.jvmImportedContextArgumentMode(
            contextCount: function.contextParameters.count,
            sourceCount: function.parameters.count,
            signatureContextCount: signature.contextParameterTypes.count,
            signatureParameterCount: signature.parameterTypes.count,
            hasReceiver: function.receiver != nil,
            hasContextMapping: !binding.contextParameterArgumentMapping.isEmpty
        )
        switch mode {
        case .explicit:
            return []
        case .implicit:
            break
        case .invalid:
            throw fail("Imported JVM context functions require implicit context arguments.", id)
        case nil:
            throw fail("Lean JVM imported context argument classification failed.", id)
        }
        let types = program.sema.types
        let typeVariables = types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let substitution = Dictionary(uniqueKeysWithValues: zip(signature.typeParameterSymbols, binding.substitutedTypeArguments)
            .compactMap { symbol, type in typeVariables[symbol].map { ($0, type) } })
        return try signature.contextParameterTypes.enumerated().map { index, type in
            let substituted = types.substituteTypeParameters(in: type, substitution: substitution, typeVarBySymbol: typeVariables)
            let symbol = binding.contextParameterReceiverSymbols.indices.contains(index) ? binding.contextParameterReceiverSymbols[index] : nil
            return try convert(contextArgument(substituted, symbol: symbol, at: id), to: method.parameters[index])
        }
    }
}



enum JVMJDKClasspathCache {
    static func load(
        image: URL,
        jimage: URL,
        patterns: [String],
        store: ContentAddressedStore? = defaultStore(),
        extract: () throws -> [JVMJDKClasspath.ClassFile]
    ) throws -> [JVMJDKClasspath.ClassFile] {
        guard let store, let key = key(image: image, jimage: jimage, patterns: patterns) else {
            return try extract()
        }
        if let data = store.load(key: key),
           let files = try? PropertyListDecoder().decode([JVMJDKClasspath.ClassFile].self, from: data),
           key == Self.key(image: image, jimage: jimage, patterns: patterns)
        {
            return files
        }

        let files = try extract()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if key == Self.key(image: image, jimage: jimage, patterns: patterns),
           let data = try? encoder.encode(files)
        {
            store.store(key: key, payload: data)
        }
        return files
    }

    private static func defaultStore() -> ContentAddressedStore? {
        if let override = ProcessInfo.processInfo.environment["KSWIFTK_JDK_CACHE_DIR"], !override.isEmpty {
            return ContentAddressedStore(rootPath: override)
        }
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return ContentAddressedStore(rootPath: caches.appendingPathComponent("kswiftk/jvm-jdk").path)
    }

    private static func key(image: URL, jimage: URL, patterns: [String]) -> String? {
        guard let imageStamp = fileStamp(image), let toolStamp = fileStamp(jimage) else { return nil }
        return ContentAddressedStore.makeKey(parts: ["jvm-jdk-classes-v1"] + imageStamp + toolStamp + patterns)
    }

    private static func fileStamp(_ url: URL) -> [String]? {
        let path = url.resolvingSymlinksInPath().path
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            return nil
        }
        // Change time catches in-place writes even when the modification time is restored.
        #if canImport(Darwin)
        let modified = info.st_mtimespec
        let changed = info.st_ctimespec
        #else
        let modified = info.st_mtim
        let changed = info.st_ctim
        #endif
        return [
            path, String(info.st_dev), String(info.st_ino), String(info.st_size),
            String(modified.tv_sec), String(modified.tv_nsec), String(changed.tv_sec), String(changed.tv_nsec),
        ]
    }
}

enum JVMJDKImageReader {
    static func read(image: URL, jimage: URL, patterns: [String]) -> [JVMJDKClasspath.ClassFile]? {
        let bin = jimage.deletingLastPathComponent()
        let java = bin.appendingPathComponent("java")
        guard FileManager.default.isExecutableFile(atPath: java.path),
              FileManager.default.isExecutableFile(atPath: bin.appendingPathComponent("javac").path),
              let root = try? JVMStdlibCatalog.resourceRoot() else { return nil }
        let source = root.appendingPathComponent("jvm/tools/ReadJDKClasses.java")
        guard FileManager.default.fileExists(atPath: source.path) else { return nil }

        let process = Process()
        let pipe = Pipe()
        process.executableURL = java
        process.arguments = ["--source", "11", source.path, patterns.joined(separator: ","), image.path]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return decode(data)
        } catch {
            return nil
        }
    }

    private static func decode(_ data: Data) -> [JVMJDKClasspath.ClassFile]? {
        var offset = 0
        func integer() -> Int? {
            guard data.count - offset >= 4 else { return nil }
            let value = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
            offset += 4
            return Int(UInt32(bigEndian: value))
        }
        func bytes() -> Data? {
            guard let count = integer(), count <= data.count - offset else { return nil }
            let start = offset
            offset += count
            return data[start..<offset]
        }
        guard let count = integer(), count <= (data.count - offset) / 8 else { return nil }
        var classes: [(key: String, file: JVMJDKClasspath.ClassFile)] = []
        classes.reserveCapacity(count)
        for _ in 0..<count {
            guard let name = bytes().flatMap({ String(data: $0, encoding: .utf8) }),
                  let slash = name.firstIndex(of: "/"), let content = bytes() else { return nil }
            let path = String(name[name.index(after: slash)...])
            guard path.hasSuffix(".class") else { return nil }
            if path.hasPrefix("META-INF/") || path.hasSuffix("module-info.class") || path.hasSuffix("package-info.class") {
                continue
            }
            classes.append((name, .init(path: path, contents: content)))
        }
        guard offset == data.count, classes.contains(where: { $0.file.path == "java/lang/Object.class" }) else {
            return nil
        }
        return classes.sorted { $0.key < $1.key }.map(\.file)
    }
}

extension JVMClasspathIndex {
    func injectJDKPathPlatformDeclarations(into context: CompilationContext) throws {
        let path = "java/nio/file/Path"
        let paths = "java/nio/file/Paths"
        let files = "java/nio/file/Files"
        let linkOption = "java/nio/file/LinkOption"

        func method(
            _ owner: String, _ name: String, _ descriptor: String,
            isStatic: Bool, isVarargs: Bool = false
        ) throws -> JVMForeignMethod {
            let (parameters, result) = try JVMDescriptor.parse(descriptor)
            var method = JVMForeignMethod(
                owner: owner, name: name, descriptor: descriptor, parameters: parameters, result: result,
                isStatic: isStatic, isInterface: !isStatic, isAbstract: !isStatic
            )
            method.isVarargs = isVarargs
            return method
        }

        func inject(_ name: String, source: String, flags: UInt16, methods: [JVMForeignMethod]) {
            guard classes[name] == nil else { return }
            let info = JVMClassInfo(name: name, flags: flags, superclass: "java/lang/Object", interfaces: [], methods: methods)
            let file = context.sourceManager.addFile(
                path: "<kswiftk-jvm>/platform/" + name + ".kt",
                contents: Data(source.utf8), origin: .residualStdlib
            )
            classes[name] = info
            sourceClasses[file] = info
        }

        inject(path, source: """
        package java.nio.file
        interface Path {
            fun toAbsolutePath(): Path
        }
        """, flags: 0x0601, methods: [
            try method(path, "toAbsolutePath", "()Ljava/nio/file/Path;", isStatic: false),
        ])
        inject(paths, source: """
        package java.nio.file
        class Paths private constructor() {
            companion object {
                external fun get(first: String, vararg more: String): Path
            }
        }
        """, flags: 0x0011, methods: [
            try method(paths, "get", "(Ljava/lang/String;[Ljava/lang/String;)Ljava/nio/file/Path;",
                       isStatic: true, isVarargs: true),
        ])
        inject(linkOption, source: """
        package java.nio.file
        enum class LinkOption { NOFOLLOW_LINKS }
        """, flags: 0x4011, methods: [])
        let filePredicate = "(Ljava/nio/file/Path;[Ljava/nio/file/LinkOption;)Z"
        inject(files, source: """
        package java.nio.file
        class Files private constructor() {
            companion object {
                external fun isRegularFile(path: Path, vararg options: LinkOption): Boolean
                external fun notExists(path: Path, vararg options: LinkOption): Boolean
            }
        }
        """, flags: 0x0011, methods: [
            try method(files, "isRegularFile", filePredicate, isStatic: true, isVarargs: true),
            try method(files, "notExists", filePredicate, isStatic: true, isVarargs: true),
        ])
    }
}

extension JVMClasspathIndex {
    func bindJDKResourceMethods(in context: CompilationContext, sema: SemaModule) {
        let interner = context.interner
        let symbols = sema.symbols
        let types = sema.types
        let urlPath = ["java", "net", "URL"].map(interner.intern)
        guard classes["java/net/URL"] != nil, let url = symbols.lookup(fqName: urlPath) else { return }
        let resultType = types.make(.classType(ClassType(classSymbol: url, args: [], nullability: .platformType)))

        for name in ["Class", "ClassLoader"] {
            let ownerPath = ["java", "lang", name].map(interner.intern)
            guard let owner = symbols.lookup(fqName: ownerPath),
                  let method = classes["java/lang/" + name]?.methods.first(where: {
                      $0.name == "getResource" && !$0.isStatic && $0.descriptor == "(Ljava/lang/String;)Ljava/net/URL;"
                  }) else { continue }
            let typeParameters = types.nominalTypeParameterSymbols(for: owner)
            let arguments = typeParameters.map { parameter in
                TypeArg.invariant(types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull))))
            }
            let receiver = types.make(.classType(ClassType(classSymbol: owner, args: arguments, nullability: .nonNull)))
            let symbol = registerSyntheticFunctionStub(
                named: method.name,
                ownerFQName: ownerPath,
                parentSymbol: owner,
                receiverType: receiver,
                parameters: syntheticFunctionParameters([("name", types.stringType)]),
                returnType: resultType,
                externalLinkName: "",
                typeParameterSymbols: typeParameters,
                classTypeParameterCount: typeParameters.count,
                updateExistingSignature: true,
                symbols: symbols,
                interner: interner
            )
            if symbol != .invalid { setMethod(method, for: symbol) }
        }
    }
}

package enum JVMStdlibCoverage {
    package static func report(_ program: JVMProgram, classFiles: [(String, Data)]) throws -> Data {
        var classes: [String: JVMClassInfo] = [:]
        for (_, bytes) in classFiles {
            var reader = JVMClassReader(bytes: Array(bytes))
            let info = try reader.read(); classes[info.name] = info
        }
        func contains(_ owner: String, _ name: String, _ descriptor: String, visited: Set<String> = []) -> Bool {
            guard !visited.contains(owner), let type = classes[owner] else { return false }
            if type.methods.contains(where: { $0.name == name && $0.descriptor == descriptor }) { return true }
            let visited = visited.union([owner])
            return ([type.superclass].compactMap { $0 } + type.interfaces).contains { contains($0, name, descriptor, visited: visited) }
        }
        let rows: [[String: Any]] = program.stdlibRequirements.map { row in
            ["owner": row.owner, "name": row.name, "descriptor": row.descriptor, "source": row.source, "status": contains(row.owner, row.name, row.descriptor) ? "jar_abi_present" : "jar_abi_missing"]
        }
        let missing = rows.filter { ($0["status"] as? String) == "jar_abi_missing" }.count
        let document: [String: Any] = [
            "schemaVersion": 1, "complete": false,
            "description": "Known text/collection/sequence API declarations; ABI presence is not execution coverage.",
            "scope": "Known text/collection/sequence ABI signatures; runtime linkage and execution are checked separately.",
            "runtimeLinkageCheck": "Scripts/validate_jvm_stdlib.py",
            "abiPresent": rows.count - missing, "abiMissing": missing, "apis": rows,
        ]
        return try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
    }
}

extension JVMPreparationPhase {
    func injectJVMStdlibSources(_ ctx: CompilationContext) throws {
        let base = try JVMStdlibCatalog.resourceRoot()
        let directory = base.appendingPathComponent("jvm/kotlin")
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { throw JVMFrontendError(message: "Missing JVM stdlib implementation directory.") }
        let platform = enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "kt" }.sorted { $0.path < $1.path }
        guard !platform.isEmpty else { throw JVMFrontendError(message: "Empty JVM stdlib implementation profile.") }
        let manifest = try JVMStdlibCatalog.manifest()
        let facades = try manifest.producerCommonSourceFacades()
        for relativePath in manifest.commonSources {
            let source = try JVMStdlibCatalog.read(relativePath, commonSource: true)
            if relativePath.hasSuffix(BundledStdlibTemplate.fileSuffix) {
                for output in try BundledStdlibTemplate.expand(source, at: relativePath) {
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
        for url in platform {
            let source = try Data(contentsOf: url)
            _ = ctx.sourceManager.addFile(path: url.path, contents: source, origin: .user)
        }
    }
}

extension JVMProgramBuilder {
    func stdlibRequirements() -> [JVMStdlibRequirement] {
        var rows: [String: JVMStdlibRequirement] = [:]
        func add(_ owner: String, _ name: String, _ descriptor: String, source: String) {
            guard owner.hasPrefix("kotlin/") else { return }
            let row = JVMStdlibRequirement(owner: owner, name: name, descriptor: descriptor, source: source)
            rows[owner + "." + name + descriptor] = row
        }
        for (symbol, entry) in textLibraryMethods {
            let method = entry.method.isSuspend ? entry.method.suspendABI : entry.method
            if method.name == "<init>" && classes.values.contains(where: { $0.name == method.owner && $0.isAnnotation }) { continue }
            add(method.owner, method.name, method.descriptor, source: sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve).joined(separator: ".") ?? "")
        }
        for (symbol, declaration) in sourceDeclarations where !declaration.modifiers.contains(.private) {
            guard let reference = references[symbol], let owner = reference.owner,
                  ["kotlin/text/", "kotlin/collections/", "kotlin/sequences/"].contains(where: owner.hasPrefix) else { continue }
            add(owner, reference.name, reference.descriptor, source: sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve).joined(separator: ".") ?? "")
        }
        for operation in JVMTextOperation.operations {
            let parameters = [operation.receiverType] + operation.parameters.map { $0.variadic ? JVMValueType.reference("[" + $0.type.descriptor, nullable: false) : $0.type }
            let name = operation.name == "isNotBlank" ? "isBlank" : operation.method ?? operation.name
            if ["isEmpty", "isNotEmpty", "uppercase", "lowercase", "reversed"].contains(operation.name) { continue }
            add(operation.owner, name, "(" + parameters.map(\.descriptor).joined() + ")" + operation.result.descriptor, source: operation.receiver + "." + operation.name)
        }
        return rows.values.sorted { ($0.owner, $0.name, $0.descriptor) < ($1.owner, $1.name, $1.descriptor) }
    }
}

extension JVMClasspathIndex {
    func isReifiedWorkBuilder(_ method: JVMForeignMethod) -> Bool {
        // A Java class can have the same facade name and descriptor. Only
        // Kotlin-origin classfile metadata identifies the reified ABI contract,
        // consistently with the classfile access planner.
        classes[method.owner]?.hasKotlinMetadata == true
            && method.owner == "androidx/work/OneTimeWorkRequestKt"
            && method.isStatic && method.name == "OneTimeWorkRequestBuilder"
            && method.descriptor == "()Landroidx/work/OneTimeWorkRequest$Builder;"
    }

    var oneTimeWorkRequestConstructor: JVMForeignMethod? {
        guard classes["androidx/work/OneTimeWorkRequestKt"]?.methods.contains(where: isReifiedWorkBuilder) == true,
              let builder = classes["androidx/work/OneTimeWorkRequest$Builder"] else { return nil }
        return builder.methods.first {
            $0.isConstructor && !$0.isProtected && $0.descriptor == "(Ljava/lang/Class;)V"
        }
    }

    func injectOneTimeWorkRequestBuilder(into ctx: CompilationContext) {
        guard oneTimeWorkRequestConstructor != nil else { return }
        let source = """
        package androidx.work
        inline fun <reified W : androidx.work.ListenableWorker> OneTimeWorkRequestBuilder(): androidx.work.OneTimeWorkRequest.Builder = null!!
        """
        oneTimeWorkRequestBuilderFile = ctx.sourceManager.addFile(
            path: "<kswiftk-jvm-import>/workmanager-builder.kt",
            contents: Data(source.utf8), origin: .residualStdlib
        )
    }
}

extension JVMFunctionBuilder {
    func importedOneTimeWorkRequestBuilder(_ binding: CallBinding, id: ExprID) throws -> JVMIntrinsicResult? {
        guard let imports = context.jvmImports, let file = imports.oneTimeWorkRequestBuilderFile,
              program.sema.symbols.symbol(binding.chosenCallee)?.declSite?.start.file == file,
              let constructor = imports.oneTimeWorkRequestConstructor else { return nil }
        guard let type = binding.substitutedTypeArguments.first.map({ program.specialized($0) }),
              case .classType = program.sema.types.kind(of: type) else {
            throw fail("OneTimeWorkRequestBuilder requires a concrete ListenableWorker class.", id)
        }
        let worker = try javaClass(program.classTokenType(type))
        return JVMIntrinsicResult(value: try constructJDK(
            constructor.owner, parameters: constructor.parameters, arguments: [worker]
        ))
    }
}
