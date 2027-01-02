#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import CompilerJVMABI
import Foundation
import Testing

@Suite
struct JVMCatalogJDKNominalBindingTests {
    private let arrayList = "java/util/ArrayList"
    private let collectionBases: Set<String> = [
        "java/util/AbstractCollection", "java/util/AbstractSet", "java/util/AbstractList",
        "java/util/AbstractMap", "java/util/ListIterator", "java/util/RandomAccess",
    ]

    private func makeContext(stdlibOnly: Bool) -> CompilationContext {
        CompilationContext(
            options: CompilerOptions(
                moduleName: "CatalogJDKNominals", inputs: ["main.kt"], outputPath: "app.jar",
                emit: .jvmJar, target: .hostDefault(), includeStdlib: false, stdlibOnly: stdlibOnly
            ),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
    }

    @Test(arguments: ["explicit", "alias", "absent", "namesake", "wrongType"])
    func inputStreamOwnerFollowsActualClassfileDemand(mode: String) throws {
        let source: String
        switch mode {
        case "explicit":
            source = """
            import java.io.InputStream
            fun skip(input: InputStream, count: Long): Long = input.skip(count)
            """
        case "alias":
            source = """
            import kotlin.io.inputStream as stream
            fun input() = byteArrayOf(7, 8).stream()
            """
        case "absent":
            source = "fun noop() {}"
        case "namesake":
            source = """
            package unrelated
            class InputStream { fun skip(count: Int): Int = count }
            fun call(input: InputStream): Int = input.skip(7)
            """
        default:
            source = """
            import java.io.InputStream
            fun wrong(input: InputStream, count: Int): Long = input.skip(count)
            """
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("InputStreamProbe.kt")
        try source.write(to: path, atomically: true, encoding: .utf8)
        let context = CompilationContext(options: CompilerOptions(
            moduleName: "InputStreamOwnership", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        for phase in CompilerDriver().makeFrontendPhases(emit: .jvmJar, includeNativeLowering: false) {
            try phase.run(context)
            if phase is SemaPhase || context.diagnostics.hasError { break }
        }
        let diagnosticCodes = context.diagnostics.diagnostics.map(\.code)
        let hasError = context.diagnostics.hasError
        if mode == "wrongType" {
            #expect(diagnosticCodes.contains("KSWIFTK-SEMA-0473"))
        } else {
            #expect(!hasError, "\(context.diagnostics.diagnostics)")
        }
        let sema = try #require(context.sema)
        let imports = try #require(context.jvmImports)
        let pathNames = ["java", "io", "InputStream"].map(context.interner.intern)
        let owners = sema.symbols.lookupAll(fqName: pathNames).filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1)
        let owner = try #require(owners.first)
        let physical = mode == "explicit" || mode == "alias" || mode == "wrongType"
        let ownerSourceFile = sema.symbols.sourceFileID(for: owner)
        let physicallyOwned = ownerSourceFile.map { imports.declarationFiles.contains($0) } ?? false
        #expect(physicallyOwned == physical)
        let skip = sema.symbols.children(of: owner).filter {
            sema.symbols.symbol($0)?.name == context.interner.intern("skip")
        }
        try #require(skip.count == 1)
        let skipSymbol = try #require(skip.first)
        let signature = try #require(sema.symbols.functionSignature(for: skipSymbol))
        let expected = physical ? sema.types.longType : sema.types.intType
        #expect(signature.parameterTypes == [expected])
        #expect(signature.returnType == expected)
        if physical {
            let ownerFile = try #require(ownerSourceFile)
            let sourceClassName = imports.sourceClassName(file: ownerFile)
            let isDeclarationFile = imports.declarationFiles.contains(ownerFile)
            #expect(sourceClassName == "java/io/InputStream")
            #expect(isDeclarationFile)
            for name in ["skip", "mark", "reset", "markSupported", "read", "available", "close"] {
                let members = sema.symbols.children(of: owner).filter {
                    sema.symbols.symbol($0)?.name == context.interner.intern(name)
                }
                try #require(!members.isEmpty)
                for member in members {
                    let memberSourceFile = sema.symbols.sourceFileID(for: member)
                    let file = try #require(memberSourceFile)
                    let isDeclarationFile = imports.declarationFiles.contains(file)
                    let externalLinkName = sema.symbols.externalLinkName(for: member)
                    #expect(isDeclarationFile)
                    #expect(externalLinkName == nil)
                }
            }
        }
    }


    @Test(arguments: ["explicit", "alias", "absent", "namesake", "compatibility", "authored"])
    func outputStreamOwnerFollowsActualClassfileDemand(mode: String) throws {
        let source: String
        switch mode {
        case "explicit":
            source = """
            import java.io.OutputStream
            class WarningBox<T>
            fun writes(out: OutputStream, bytes: ByteArray) {
                out.write(1); out.write(bytes); out.write(bytes, 0, 1)
                out.flush(); out.close()
            }
            """
        case "alias":
            source = "import java.io.OutputStream as Sink\nfun write(out: Sink) { out.write(1) }"
        case "absent":
            source = "fun noop() {}"
        case "namesake":
            source = "package unrelated\nclass OutputStream { fun write(value: Int) {} }\nfun call(out: OutputStream) { out.write(1) }"
        case "compatibility":
            source = "import java.io.OutputStream\nfun write(out: OutputStream, bytes: List<Int>) { out.write(bytes); out.buffered(); out.buffered(8) }"
        default:
            source = """
            import java.io.OutputStream
            class Tracking : OutputStream() {
                override fun write(value: Int) {}
                override fun toString(): String = "authored"
            }
            """
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("OutputStreamProbe.kt")
        try source.write(to: path, atomically: true, encoding: .utf8)
        let context = CompilationContext(options: CompilerOptions(
            moduleName: "OutputStreamOwnership", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        for phase in CompilerDriver().makeFrontendPhases(emit: .jvmJar, includeNativeLowering: false) {
            try phase.run(context)
            if phase is SemaPhase || context.diagnostics.hasError { break }
        }
        let hasError = context.diagnostics.hasError
        #expect(!hasError, "\(context.diagnostics.diagnostics)")
        let overlapWarnings = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.OutputStream")
        }
        #expect(overlapWarnings.isEmpty)
        let sema = try #require(context.sema)
        let imports = try #require(context.jvmImports)
        let owners = sema.symbols.lookupAll(fqName: ["java", "io", "OutputStream"].map(context.interner.intern))
            .filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1)
        let owner = try #require(owners.first)
        let physical = mode != "absent" && mode != "namesake"
        let file = sema.symbols.sourceFileID(for: owner)
        let physicallyOwned = file.map { imports.declarationFiles.contains($0) } ?? false
        #expect(physicallyOwned == physical)
        let members = sema.symbols.children(of: owner)
        let links = members.compactMap { sema.symbols.externalLinkName(for: $0) }
        #expect(links.contains("__kk_output_stream_write_bytes"))
        #expect(links.contains("__kk_output_stream_buffered"))
        #expect(links.contains("__kk_output_stream_buffered_sized"))
        if physical {
            let ownerFile = try #require(file)
            let sourceClassName = imports.sourceClassName(file: ownerFile)
            #expect(sourceClassName == "java/io/OutputStream")
            let actual = members.compactMap { id -> String? in
                guard let sourceFile = sema.symbols.sourceFileID(for: id),
                      imports.declarationFiles.contains(sourceFile),
                      let method = imports.method(for: id), method.owner == "java/io/OutputStream" else { return nil }
                let link = sema.symbols.externalLinkName(for: id)
                #expect(link == nil)
                return method.name + method.descriptor
            }
            let retainedList = members.filter {
                sema.symbols.externalLinkName(for: $0) == "__kk_output_stream_write_bytes"
            }
            try #require(retainedList.count == 1)
            let listMember = try #require(retainedList.first)
            let listSignature = try #require(sema.symbols.functionSignature(for: listMember))
            let listOwner = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "collections", "List"].map(context.interner.intern)))
            let listType = sema.types.make(.classType(ClassType(
                classSymbol: listOwner, args: [.out(sema.types.intType)], nullability: .nonNull
            )))
            #expect(listSignature.parameterTypes == [listType])
            let listIsSourceBacked = sema.symbols.isSourceBackedSymbol(listMember)
            #expect(!listIsSourceBacked)
            if mode == "compatibility" {
                let ast = try #require(context.ast)
                let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                    guard case let .memberCall(_, name, _, _, range) = expr,
                          context.sourceManager.origin(of: range.start.file) == .user,
                          context.interner.resolve(name) == "write" else { return nil }
                    return ExprID(rawValue: Int32(index))
                }
                let call = try #require(calls.first)
                let selected = sema.bindings.callBinding(for: call)?.chosenCallee
                #expect(selected == listMember)
            }
            for method in ["write(I)V", "write([B)V", "write([BII)V", "flush()V", "close()V"] {
                #expect(actual.contains(method))
            }
            #expect(!links.contains("__kk_io_stream_to_string"))
            #expect(!links.contains("__kk_output_stream_write_byte"))
            #expect(!links.contains("__kk_output_stream_write_range"))
            #expect(!links.contains("__kk_output_stream_flush"))
            #expect(!links.contains("__kk_output_stream_close_throwing"))
            if mode == "explicit" {
                // A true same-signature duplicate and an unknown argument
                // must still warn on the actual imported classfile owner.
                let write = try #require(members.first { id in
                    imports.method(for: id)?.descriptor == "(I)V"
                        && imports.method(for: id)?.name == "write"
                })
                let signature = try #require(sema.symbols.functionSignature(for: write))
                let name = context.interner.intern("write")
                let ownerName = try #require(sema.symbols.symbol(owner)?.fqName)
                let duplicate = sema.symbols.define(kind: .function, name: name,
                    fqName: ownerName + [name], declSite: nil, visibility: .public, flags: [.synthetic])
                sema.symbols.setParentSymbol(owner, for: duplicate)
                sema.symbols.setExternalLinkName("diagnostic-only-duplicate", for: duplicate)
                for parameterType in [signature.parameterTypes[0], sema.types.errorType] {
                    sema.symbols.setFunctionSignature(FunctionSignature(receiverType: signature.receiverType,
                        parameterTypes: [parameterType], returnType: signature.returnType), for: duplicate)
                    let diagnostics = DiagnosticEngine()
                    sema.bundledIndex.warnSyntheticOverlaps(symbols: sema.symbols, types: sema.types,
                        diagnostics: diagnostics, interner: context.interner, sourceManager: context.sourceManager)
                    let warnings = diagnostics.diagnostics.filter {
                        $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.OutputStream")
                    }
                    #expect(warnings.count == 1)
                }
                // A final generic root is not a disjointness proof: the
                // two projections can share WarningBox<Nothing>, even
                // though neither projected type is a subtype of the other.
                let box = try #require(sema.symbols.lookupNominal(
                    fqName: [context.interner.intern("WarningBox")]))
                let left = sema.types.make(.classType(ClassType(
                    classSymbol: box, args: [.out(sema.types.intType)])))
                let right = sema.types.make(.classType(ClassType(
                    classSymbol: box, args: [.out(sema.types.longType)])))
                let leftSubtype = sema.types.isSubtype(left, right)
                let rightSubtype = sema.types.isSubtype(right, left)
                #expect(!leftSubtype && !rightSubtype)
                sema.symbols.setFunctionSignature(FunctionSignature(receiverType: signature.receiverType,
                    parameterTypes: [left], returnType: signature.returnType), for: write)
                defer { sema.symbols.setFunctionSignature(signature, for: write) }
                sema.symbols.setFunctionSignature(FunctionSignature(receiverType: signature.receiverType,
                    parameterTypes: [right], returnType: signature.returnType), for: duplicate)
                let diagnostics = DiagnosticEngine()
                sema.bundledIndex.warnSyntheticOverlaps(symbols: sema.symbols, types: sema.types,
                    diagnostics: diagnostics, interner: context.interner, sourceManager: context.sourceManager)
                let warnings = diagnostics.diagnostics.filter {
                    $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.OutputStream")
                }
                #expect(warnings.count == 1)
            }
        }
    }

    @Test(arguments: [false, true])
    func linkedJDKOwnersFollowActualCatalogFileIdentity(stdlibOnly: Bool) throws {
        let context = makeContext(stdlibOnly: stdlibOnly)
        try JVMStdlibCatalog.injectDeclarations(into: context)
        let expected = stdlibOnly ? collectionBases.union([arrayList]) : [arrayList]
        #expect(Set(context.jvmCatalogJDKNominalFiles.keys) == expected)
        let actualCatalogNames = try JVMStdlibCatalog.nominalNames(in: context)
        #expect(expected.isSubset(of: actualCatalogNames))
        #expect(Set(context.jvmCatalogJDKNominalFiles.values).isSubset(of: context.jvmStdlibDeclarationFiles))
        let original = try #require(context.jvmCatalogJDKNominalFiles[arrayList])
        let renamed = context.sourceManager.addFile(
            path: "renamed-catalog.kt", contents: context.sourceManager.contents(of: original), origin: .residualStdlib
        )
        context.jvmStdlibDeclarationFiles.remove(original)
        context.jvmStdlibDeclarationFiles.insert(renamed)
        context.jvmCatalogJDKNominalFiles[arrayList] = renamed

        // A real existing JDK class wins over synthetic metadata, but its
        // source projection must be associated with the renamed FileID.
        let index = JVMClasspathIndex()
        let existing = JVMClassInfo(name: arrayList, flags: 0x0011, superclass: "fixture/Existing",
                                    interfaces: [], methods: [])
        index.classes[arrayList] = existing
        let abstract = "java/util/AbstractList"
        if stdlibOnly {
            index.classes[abstract] = JVMClassInfo(name: abstract, flags: 0x0001, superclass: "fixture/Base",
                                                    interfaces: [], methods: [])
        }
        try index.injectJDKPlatformDeclarations(into: context)
        #expect(index.sourceClasses[renamed]?.name == arrayList)
        #expect(index.sourceClasses[renamed]?.superclass == "fixture/Existing")
        #expect(index.sourceClasses[original] == nil)
        #expect(index.classes[arrayList]?.flags == 0x0011)
        if stdlibOnly {
            #expect(index.classes[abstract]?.superclass == "fixture/Base")
            #expect(collectionBases.allSatisfy { index.classes[$0] != nil })
            #expect(index.classes["java/util/AbstractCollection"]?.methods.map(\.descriptor) == [
                "()V", "()I", "()Z", "(Ljava/lang/Object;)Z", "(Ljava/util/Collection;)Z", "()Ljava/util/Iterator;",
            ])
            let inherited = try #require(index.classes["java/util/AbstractCollection"]?.methods.first(where: { $0.name == "containsAll" }))
            #expect(inherited.owner == "java/util/AbstractCollection")
            #expect(inherited.descriptor == "(Ljava/util/Collection;)Z")
            #expect(!inherited.isStatic && !inherited.isInterface && !inherited.isAbstract)
        } else {
            #expect(collectionBases.allSatisfy { index.classes[$0] == nil })
        }
    }

    @Test
    func unownedVirtualPathsCannotClaimJDKNominals() throws {
        let context = makeContext(stdlibOnly: true)
        let source = try JVMStdlibCatalog.read("declarations/JavaArrayList.kt")
        let collections = try JVMStdlibCatalog.read("declarations/JavaCollections.kt")
        let user = context.sourceManager.addFile(path: "<kswiftk-jvm>/javaArrayList.kt", contents: source, origin: .user)
        _ = context.sourceManager.addFile(path: "<kswiftk-jvm>/javaCollections.kt", contents: collections, origin: .residualStdlib)
        let index = JVMClasspathIndex()
        try index.injectJDKPlatformDeclarations(into: context)
        #expect(index.sourceClasses[user] == nil)
        #expect(index.classes[arrayList] == nil)
        #expect(collectionBases.allSatisfy { index.classes[$0] == nil })
    }

    @Test
    func missingRealArrayListStillReceivesConstructorContract() throws {
        let context = makeContext(stdlibOnly: false)
        try JVMStdlibCatalog.injectDeclarations(into: context)
        let file = try #require(context.jvmCatalogJDKNominalFiles[arrayList])
        let index = JVMClasspathIndex()
        try index.injectJDKPlatformDeclarations(into: context)
        #expect(index.sourceClasses[file]?.name == arrayList)
        #expect(index.classes[arrayList]?.methods.map(\.descriptor) == ["()V"])
    }
    @Test
    func jdkMapGetOverridesRetainIndexedOperatorAuthority() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func semaContext(_ source: String) throws -> CompilationContext {
            let path = root.appendingPathComponent("main.kt")
            try source.write(to: path, atomically: true, encoding: .utf8)
            let context = CompilationContext(options: CompilerOptions(
                moduleName: "JDKMapGet", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
                emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
            ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            // This tests declaration authority in Sema. The normal JVM
            // frontend continues into executable indexed-call planning.
            for phase in CompilerDriver().makeFrontendPhases(emit: .jvmJar, includeNativeLowering: false) {
                try phase.run(context)
                if phase is SemaPhase || context.diagnostics.hasError { break }
            }
            return context
        }
        let good = try semaContext("""
            class InheritedHash : java.util.HashMap<String,String>()
            fun hash(m:java.util.HashMap<String,String>):String? = m["x"]
            fun linked(m:java.util.LinkedHashMap<String,String>):String? = m["x"]
            fun tree(m:java.util.TreeMap<String,String>):String? = m["x"]
            fun inherited(m:InheritedHash):String? = m["x"]
            fun direct(m:java.util.HashMap<String,String>):String? = m.get("x")
            """)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let context = good
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let name = context.interner.intern("get")
        var indexedOwners: [String] = []
        var direct = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let isIndexed: Bool
            switch ast.arena.expr(id) {
            case .indexedAccess:
                isIndexed = true
            case let .memberCall(_, callee, _, _, _) where callee == name:
                isIndexed = false
            default:
                continue
            }
            guard let range = ast.arena.exprRange(id), context.sourceManager.origin(of: range.start.file) == .user else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(selected.flags.contains(.operatorFunction))
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: id) == sema.types.makeNullable(sema.types.stringType))
            let owner = selected.fqName.dropLast().map(context.interner.resolve).joined(separator: ".")
            if isIndexed {
                indexedOwners.append(owner)
            } else {
                #expect(owner == "java.util.HashMap")
                direct += 1
            }
        }
        #expect(indexedOwners.sorted() == ["java.util.HashMap", "java.util.HashMap", "java.util.LinkedHashMap", "java.util.TreeMap"])
        #expect(direct == 1)

        // Neighboring physical Java methods still use their original
        // platform signatures; the explicit authored intent is per row.
        let imports = try #require(context.jvmImports)
        for (owner, member, platformParameter, platformReturn) in [
            ("HashMap", "put", true, true),
            ("HashMap", "putAll", true, false),
            ("SortedMap", "comparator", false, true),
            ("SortedMap", "headMap", true, true),
        ] {
            let path = ["java", "util", owner, member].map(context.interner.intern)
            let symbol = try #require(sema.symbols.lookupAll(fqName: path).first {
                sema.symbols.symbol($0)?.kind == .function
            })
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            let method = try #require(imports.method(for: symbol))
            #expect(!method.preservesAuthoredSignature)
            #expect(sema.symbols.isJVMJavaMethod(symbol))
            if platformParameter {
                #expect(signature.parameterTypes.allSatisfy { sema.types.nullability(of: $0) == .platformType })
            }
            if platformReturn {
                #expect(sema.types.nullability(of: signature.returnType) == .platformType)
            }
        }

        let bad = try semaContext("""
            class Own { fun get(key:String):String = key }
            fun bad(o:Own) = o["x"]
            """)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0432"])
    }

    @Test
    func jdkMapIndexedGetsUseSelectedPhysicalMethod() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("main.kt")
        try """
            class InheritedHash : java.util.HashMap<String,String>()
            fun hash(m:java.util.HashMap<String,String>):String? = m["x"]
            fun linked(m:java.util.LinkedHashMap<String,String>):String? = m["x"]
            fun tree(m:java.util.TreeMap<String,String>):String? = m["x"]
            fun inherited(m:InheritedHash):String? = m["x"]
            fun direct(m:java.util.HashMap<String,String>):String? = m.get("x")
            """.write(to: path, atomically: true, encoding: .utf8)
        let frontend = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "JDKMapPhysicalGet", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
        ))
        try #require(!frontend.diagnostics.contains { $0.severity == .error }, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)
        for (function, owner) in [
            ("hash", "java/util/HashMap"), ("linked", "java/util/LinkedHashMap"),
            ("tree", "java/util/TreeMap"), ("inherited", "java/util/HashMap"), ("direct", "java/util/HashMap"),
        ] {
            let body = try #require(program.functions.first { $0.reference.name == function })
            let calls = body.instructions.compactMap { instruction -> JVMForeignMethod? in
                guard case let .foreignCall(method, _, _, _) = instruction,
                      method.name == "get" else { return nil }
                return method
            }
            let method = try #require(calls.first)
            #expect(calls.count == 1)
            #expect(method.owner == owner)
            #expect(method.descriptor == "(Ljava/lang/Object;)Ljava/lang/Object;")
            #expect(!method.isStatic && !method.isInterface)
        }
    }

    @Test(arguments: ["explicit", "alias", "absent", "namesake", "authored"])
    func readerOwnerFollowsActualClassfileDemand(mode: String) throws {
        let source: String
        switch mode {
        case "explicit":
            source = """
            import java.io.Reader
            fun readAll(reader: Reader, buffer: CharArray, count: Long) {
                reader.read(buffer); reader.read(buffer, 0, 1); reader.read()
                reader.skip(count); reader.ready(); reader.markSupported()
                reader.mark(1); reader.reset(); reader.close()
            }
            """
        case "alias":
            source = "import java.io.Reader as Source\nfun read(reader: Source, buffer: CharArray): Int = reader.read(buffer)"
        case "absent":
            source = "fun noop() {}"
        case "namesake":
            source = "package unrelated\nclass Reader { fun read(): Int = 1 }\nfun read(reader: Reader): Int = reader.read()"
        default:
            source = """
            import java.io.Reader
            class LocalReader : Reader() {
                override fun read(buffer: CharArray): Int = 1
                override fun read(buffer: CharArray, offset: Int, length: Int): Int = 2
                override fun close() {}
            }
            """
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("ReaderProbe.kt")
        try source.write(to: path, atomically: true, encoding: .utf8)
        let context = CompilationContext(options: CompilerOptions(
            moduleName: "ReaderOwnership", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        for phase in CompilerDriver().makeFrontendPhases(emit: .jvmJar, includeNativeLowering: false) {
            try phase.run(context)
            if phase is SemaPhase || context.diagnostics.hasError { break }
        }
        let hasError = context.diagnostics.hasError
        #expect(!hasError, "\(context.diagnostics.diagnostics)")
        let warnings = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.Reader")
        }
        #expect(warnings.isEmpty)
        let sema = try #require(context.sema)
        let imports = try #require(context.jvmImports)
        let owners = sema.symbols.lookupAll(fqName: ["java", "io", "Reader"].map(context.interner.intern))
            .filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1)
        let owner = try #require(owners.first)
        let physical = mode != "absent" && mode != "namesake"
        let ownerFile = sema.symbols.sourceFileID(for: owner)
        let physicallyOwned = ownerFile.map { imports.declarationFiles.contains($0) } ?? false
        #expect(physicallyOwned == physical)
        let members = sema.symbols.children(of: owner)
        let links = members.compactMap { sema.symbols.externalLinkName(for: $0) }
        if physical {
            let file = try #require(ownerFile)
            #expect(imports.sourceClassName(file: file) == "java/io/Reader")
            let actual = members.compactMap { id -> String? in
                guard let method = imports.method(for: id), method.owner == "java/io/Reader" else { return nil }
                let declaration = sema.symbols.symbol(id)
                let memberFile = sema.symbols.sourceFileID(for: id)
                let declarationFile = declaration?.declSite?.start.file
                #expect(declarationFile == file)
                if method.name == "<init>" {
                    // Imported constructors own a physical declaration site,
                    // not the ordinary function source-file index.
                    #expect(declaration?.kind == .constructor)
                } else {
                    #expect(declaration?.kind == .function)
                    #expect(memberFile == file)
                }
                let link = sema.symbols.externalLinkName(for: id)
                #expect(link == nil)
                return method.name + method.descriptor
            }
            for descriptor in ["read([C)I", "read([CII)I", "read()I", "skip(J)J", "ready()Z",
                               "markSupported()Z", "mark(I)V", "reset()V", "close()V"] {
                #expect(actual.contains(descriptor))
            }
            for constructor in ["<init>()V", "<init>(Ljava/lang/Object;)V"] {
                #expect(actual.contains(constructor))
            }
            let directSupertypes = sema.symbols.directSupertypes(for: owner).compactMap {
                sema.symbols.symbol($0)?.fqName.map(context.interner.resolve).joined(separator: ".")
            }
            #expect(directSupertypes.contains("java.lang.Readable"))
            #expect(directSupertypes.contains("java.io.Closeable"))
            #expect(!links.contains("__kk_reader_read"))
            #expect(!links.contains("__kk_reader_read_range"))
        } else {
            #expect(links.contains("__kk_reader_read"))
            #expect(links.contains("__kk_reader_read_range"))
        }
        let buffered = try #require(sema.symbols.lookupNominal(
            fqName: ["java", "io", "BufferedReader"].map(context.interner.intern)))
        let bufferedLinks = sema.symbols.children(of: buffered).compactMap { sema.symbols.externalLinkName(for: $0) }
        #expect(bufferedLinks.contains("__kk_buffered_reader_readLines"))
        #expect(bufferedLinks.contains("__kk_buffered_reader_iterator"))
    }

    @Test(arguments: ["explicit", "alias", "absent", "namesake", "authored"])
    func writerOwnerFollowsActualClassfileDemand(mode: String) throws {
        let source: String
        switch mode {
        case "explicit":
            source = """
            import java.io.Writer
            fun writeAll(writer: Writer, buffer: CharArray) {
                writer.write(buffer); writer.write(buffer, 0, 1); writer.write(65)
                writer.write("text"); writer.write("text", 1, 2)
                writer.flush(); writer.close()
            }
            """
        case "alias":
            source = "import java.io.Writer as Source\nfun write(writer: Source, buffer: CharArray) = writer.write(buffer)"
        case "absent":
            source = "fun noop() {}"
        case "namesake":
            source = "package unrelated\nclass Writer { fun write(): Int = 1 }\nfun write(writer: Writer): Int = writer.write()"
        default:
            source = """
            import java.io.Writer
            class LocalWriter : Writer() {
                override fun write(buffer: CharArray, offset: Int, length: Int) {}
                override fun flush() {}
                override fun close() {}
            }
            """
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("WriterProbe.kt")
        try source.write(to: path, atomically: true, encoding: .utf8)
        let context = CompilationContext(options: CompilerOptions(
            moduleName: "WriterOwnership", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        for phase in CompilerDriver().makeFrontendPhases(emit: .jvmJar, includeNativeLowering: false) {
            try phase.run(context)
            if phase is SemaPhase || context.diagnostics.hasError { break }
        }
        let hasError = context.diagnostics.hasError
        #expect(!hasError, "\(context.diagnostics.diagnostics)")
        let warnings = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.Writer")
        }
        #expect(warnings.isEmpty)
        let sema = try #require(context.sema)
        let imports = try #require(context.jvmImports)
        let owners = sema.symbols.lookupAll(fqName: ["java", "io", "Writer"].map(context.interner.intern))
            .filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1)
        let owner = try #require(owners.first)
        let physical = mode != "absent" && mode != "namesake"
        let ownerFile = sema.symbols.sourceFileID(for: owner)
        let physicallyOwned = ownerFile.map { imports.declarationFiles.contains($0) } ?? false
        #expect(physicallyOwned == physical)
        let members = sema.symbols.children(of: owner)
        let links = members.compactMap { sema.symbols.externalLinkName(for: $0) }
        if physical {
            let file = try #require(ownerFile)
            #expect(imports.sourceClassName(file: file) == "java/io/Writer")
            let actual = members.compactMap { id -> String? in
                guard let method = imports.method(for: id), method.owner == "java/io/Writer" else { return nil }
                let declaration = sema.symbols.symbol(id)
                let memberFile = sema.symbols.sourceFileID(for: id)
                let declarationFile = declaration?.declSite?.start.file
                #expect(declarationFile == file)
                if method.name == "<init>" {
                    // Imported constructors own a physical declaration site,
                    // not the ordinary function source-file index.
                    #expect(declaration?.kind == .constructor)
                } else {
                    #expect(declaration?.kind == .function)
                    #expect(memberFile == file)
                }
                let link = sema.symbols.externalLinkName(for: id)
                #expect(link == nil)
                return method.name + method.descriptor
            }
            for descriptor in ["write([C)V", "write([CII)V", "write(I)V", "write(Ljava/lang/String;)V",
                               "write(Ljava/lang/String;II)V", "flush()V", "close()V"] {
                #expect(actual.contains(descriptor))
            }
            for constructor in ["<init>()V", "<init>(Ljava/lang/Object;)V"] {
                #expect(actual.contains(constructor))
            }
            let directSupertypes = sema.symbols.directSupertypes(for: owner).compactMap {
                sema.symbols.symbol($0)?.fqName.map(context.interner.resolve).joined(separator: ".")
            }
            // The catalog may project the physical Appendable edge to its covered Kotlin declaration.
            #expect(directSupertypes.contains("java.lang.Appendable") || directSupertypes.contains("kotlin.text.Appendable"))
            #expect(directSupertypes.contains("java.io.Closeable"))
            #expect(directSupertypes.contains("java.io.Flushable"))
            #expect(!links.contains("__kk_buffered_writer_write"))
            #expect(!links.contains("__kk_buffered_writer_write_range"))
            #expect(!links.contains("__kk_buffered_writer_flush"))
            #expect(!links.contains("__kk_buffered_writer_close_throwing"))
        } else {
            #expect(links.contains("__kk_buffered_writer_write"))
            #expect(links.contains("__kk_buffered_writer_write_range"))
            #expect(links.contains("__kk_buffered_writer_flush"))
            #expect(links.contains("__kk_buffered_writer_close_throwing"))
        }
        let buffered = try #require(sema.symbols.lookupNominal(
            fqName: ["java", "io", "BufferedWriter"].map(context.interner.intern)))
        let bufferedLinks = sema.symbols.children(of: buffered).compactMap { sema.symbols.externalLinkName(for: $0) }
        #expect(bufferedLinks.contains("__kk_buffered_writer_new_line"))
        #expect(bufferedLinks.contains("__kk_buffered_writer_write_range"))
    }

    @Test(arguments: ["explicit", "alias", "absent", "namesake", "authored"])
    func byteArrayOutputStreamOwnerFollowsActualClassfileDemand(mode: String) throws {
        let source: String
        switch mode {
        case "explicit":
            source = """
            import java.io.ByteArrayOutputStream
            fun use(stream: ByteArrayOutputStream): ByteArray {
                val empty = ByteArrayOutputStream()
                val sized = ByteArrayOutputStream(1)
                empty.write(65); sized.reset()
                stream.size(); stream.toString(); stream.close()
                return stream.toByteArray()
            }
            """
        case "alias":
            source = "import java.io.ByteArrayOutputStream as Sink\nfun size(stream: Sink): Int = stream.size()"
        case "absent":
            source = "fun noop() {}"
        case "namesake":
            source = "package unrelated\nclass ByteArrayOutputStream { fun size(): Int = 1 }\nfun size(stream: ByteArrayOutputStream): Int = stream.size()"
        default:
            source = """
            import java.io.ByteArrayOutputStream
            class LocalBytes : ByteArrayOutputStream(1) {
                override fun toString(): String = "authored"
            }
            """
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("ByteArrayOutputStreamProbe.kt")
        try source.write(to: path, atomically: true, encoding: .utf8)
        let context = CompilationContext(options: CompilerOptions(
            moduleName: "ByteArrayOutputStreamOwnership", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        for phase in CompilerDriver().makeFrontendPhases(emit: .jvmJar, includeNativeLowering: false) {
            try phase.run(context)
            if phase is SemaPhase || context.diagnostics.hasError { break }
        }
        let hasError = context.diagnostics.hasError
        #expect(!hasError, "\(context.diagnostics.diagnostics)")
        let warnings = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.ByteArrayOutputStream")
        }
        #expect(warnings.isEmpty)
        let sema = try #require(context.sema)
        let imports = try #require(context.jvmImports)
        let owners = sema.symbols.lookupAll(fqName: ["java", "io", "ByteArrayOutputStream"].map(context.interner.intern))
            .filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1)
        let owner = try #require(owners.first)
        let physical = mode != "absent" && mode != "namesake"
        let ownerFile = sema.symbols.sourceFileID(for: owner)
        let physicallyOwned = ownerFile.map { imports.declarationFiles.contains($0) } ?? false
        #expect(physicallyOwned == physical)
        let members = sema.symbols.children(of: owner)
        let links = members.compactMap { sema.symbols.externalLinkName(for: $0) }
        if physical {
            let file = try #require(ownerFile)
            #expect(imports.sourceClassName(file: file) == "java/io/ByteArrayOutputStream")
            let actual = members.compactMap { id -> String? in
                guard let method = imports.method(for: id), method.owner == "java/io/ByteArrayOutputStream" else { return nil }
                let declaration = sema.symbols.symbol(id)
                let memberFile = sema.symbols.sourceFileID(for: id)
                let declarationFile = declaration?.declSite?.start.file
                #expect(declarationFile == file)
                if method.name == "<init>" {
                    // Imported constructors own a physical declaration site,
                    // not the ordinary function source-file index.
                    #expect(declaration?.kind == .constructor)
                } else {
                    #expect(declaration?.kind == .function)
                    #expect(memberFile == file)
                }
                let link = sema.symbols.externalLinkName(for: id)
                #expect(link == nil)
                return method.name + method.descriptor
            }
            for descriptor in ["toByteArray()[B", "reset()V", "size()I", "toString()Ljava/lang/String;",
                               "write(I)V", "write([BII)V", "close()V"] {
                #expect(actual.contains(descriptor))
            }
            for constructor in ["<init>()V", "<init>(I)V"] {
                #expect(actual.contains(constructor))
            }
            let directSupertypes = sema.symbols.directSupertypes(for: owner).compactMap {
                sema.symbols.symbol($0)?.fqName.map(context.interner.resolve).joined(separator: ".")
            }
            #expect(directSupertypes.contains("java.io.OutputStream"))
            #expect(!links.contains { $0.hasPrefix("__kk_bytearray_output_stream_") })
        } else {
            for link in ["new_default", "new", "to_byte_array", "reset", "size", "to_string"] {
                #expect(links.contains("__kk_bytearray_output_stream_" + link))
            }
        }
    }

    @Test(arguments: ["explicit", "alias", "absent", "namesake", "authored"])
    func bufferedInputStreamOwnerFollowsActualClassfileDemand(mode: String) throws {
        let source: String
        switch mode {
        case "explicit":
            source = """
            import java.io.InputStream
            import java.io.FilterInputStream
            import java.io.BufferedInputStream
            fun use(input: InputStream): FilterInputStream {
                val stream = BufferedInputStream(input)
                val sized = BufferedInputStream(input, 2)
                stream.read(); sized.mark(1); sized.reset()
                stream.skip(4294967297L); stream.close()
                return stream
            }
            """
        case "alias":
            source = "import java.io.BufferedInputStream as Buffer\nimport java.io.InputStream\nfun wrap(stream: InputStream): Buffer = Buffer(stream, 2)"
        case "absent":
            source = "fun noop() {}"
        case "namesake":
            source = "package unrelated\nclass BufferedInputStream { fun read(): Int = 1 }\nfun read(stream: BufferedInputStream): Int = stream.read()"
        default:
            source = """
            import java.io.BufferedInputStream
            import java.io.InputStream
            class LocalBuffer(input: InputStream) : BufferedInputStream(input, 2) {
                override fun read(): Int = 91
                override fun close() {}
            }
            """
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("BufferedInputStreamProbe.kt")
        try source.write(to: path, atomically: true, encoding: .utf8)
        let context = CompilationContext(options: CompilerOptions(
            moduleName: "BufferedInputStreamOwnership", inputs: [path.path], outputPath: root.appendingPathComponent("app.jar").path,
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false
        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        for phase in CompilerDriver().makeFrontendPhases(emit: .jvmJar, includeNativeLowering: false) {
            try phase.run(context)
            if phase is SemaPhase || context.diagnostics.hasError { break }
        }
        let hasError = context.diagnostics.hasError
        #expect(!hasError, "\(context.diagnostics.diagnostics)")
        let warnings = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.BufferedInputStream")
        }
        #expect(warnings.isEmpty)
        let sema = try #require(context.sema)
        let imports = try #require(context.jvmImports)
        let owners = sema.symbols.lookupAll(fqName: ["java", "io", "BufferedInputStream"].map(context.interner.intern))
            .filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1)
        let owner = try #require(owners.first)
        let physical = mode != "absent" && mode != "namesake"
        let ownerFile = sema.symbols.sourceFileID(for: owner)
        let physicallyOwned = ownerFile.map { imports.declarationFiles.contains($0) } ?? false
        #expect(physicallyOwned == physical)
        let members = sema.symbols.children(of: owner)
        let links = members.compactMap { sema.symbols.externalLinkName(for: $0) }
        if physical {
            let file = try #require(ownerFile)
            #expect(imports.sourceClassName(file: file) == "java/io/BufferedInputStream")
            let actual = members.compactMap { id -> String? in
                guard let method = imports.method(for: id), method.owner == "java/io/BufferedInputStream" else { return nil }
                let declaration = sema.symbols.symbol(id)
                let memberFile = sema.symbols.sourceFileID(for: id)
                let declarationFile = declaration?.declSite?.start.file
                #expect(declarationFile == file)
                if method.name == "<init>" {
                    // Imported constructors own a physical declaration site,
                    // not the ordinary function source-file index.
                    #expect(declaration?.kind == .constructor)
                } else {
                    #expect(declaration?.kind == .function)
                    #expect(memberFile == file)
                }
                let link = sema.symbols.externalLinkName(for: id)
                #expect(link == nil)
                return method.name + method.descriptor
            }
            for descriptor in ["read()I", "read([BII)I", "skip(J)J", "available()I",
                               "mark(I)V", "reset()V", "markSupported()Z", "close()V"] {
                #expect(actual.contains(descriptor))
            }
            for constructor in ["<init>(Ljava/io/InputStream;)V", "<init>(Ljava/io/InputStream;I)V"] {
                #expect(actual.contains(constructor))
            }
            let directSupertypes = sema.symbols.directSupertypes(for: owner).compactMap {
                sema.symbols.symbol($0)?.fqName.map(context.interner.resolve).joined(separator: ".")
            }
            #expect(directSupertypes.contains("java.io.FilterInputStream"))
            #expect(!directSupertypes.contains("java.io.InputStream"))
            #expect(links.isEmpty)

        } else {
            let directSupertypes = sema.symbols.directSupertypes(for: owner).compactMap {
                sema.symbols.symbol($0)?.fqName.map(context.interner.resolve).joined(separator: ".")
            }
            #expect(directSupertypes == ["java.io.InputStream"])
            #expect(links.isEmpty)
        }
    }

}
#endif
