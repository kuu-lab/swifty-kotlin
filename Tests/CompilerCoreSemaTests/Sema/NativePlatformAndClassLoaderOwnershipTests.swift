@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct NativePlatformOwnershipTests {
    @Test
    func nativePlatformFallbackDoesNotClaimBundledNominalWithoutOldMarker() throws {
        let interner = StringInterner()
        let platform = ["kotlin", "native", "Platform"].map(interner.intern)
        let marker = BundledMemberKey(ownerFQName: platform, name: interner.intern("canAccessUnaligned"), arity: 0)
        let cases: [(BundledDeclarationIndex, Bool)] = [
            (.init(nominalFQNames: [platform]), false),
            (.init(keys: [marker]), false),
            (.empty, true),
        ]

        for (index, expectsFallback) in cases {
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            DataFlowSemaPhase().registerSyntheticNativePlatformStubs(
                symbols: symbols, types: types, interner: interner, bundledIndex: index
            )
            let object = symbols.lookup(fqName: platform)
            #expect((object != nil) == expectsFallback)
            let processors = symbols.lookup(
                fqName: platform + [interner.intern("getAvailableProcessors")]
            )
            #expect((processors != nil) == expectsFallback)
            if expectsFallback {
                let callable = try #require(processors)
                #expect(symbols.parentSymbol(for: callable) == object)
                #expect(symbols.functionSignature(for: callable)?.parameterTypes.isEmpty == true)
                #expect(symbols.functionSignature(for: callable)?.returnType == types.intType)
                #expect(symbols.externalLinkName(for: callable) == "kk_platform_getAvailableProcessors")
            }
        }
    }
}

@Suite
struct NativeClassLoaderSourceOwnershipTests {
    @Test
    func jvmWithoutClassfilesKeepsTheExistingClassLoaderShell() throws {
        let ctx = makeContextFromSource("fun noop() {}", includeStdlib: false)
        let index = JVMClasspathIndex()
        try index.injectJDKPlatformDeclarations(into: ctx)
        let info = try #require(index.classes["java/lang/ClassLoader"])
        #expect(info.methods.isEmpty)
        #expect(info.flags == 0x0401)
        let path = "<kswiftk-jvm>/platform/java/lang/ClassLoader.kt"
        let file = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.path(of: $0) == path })
        #expect(index.sourceClasses[file]?.name == "java/lang/ClassLoader")
        #expect(ctx.jvmJDKPlatformDeclarationFiles.contains(file))
    }

    @Test
    func userClassLoaderAndFactoryOwnTheirNames() throws {
        let ctx = makeContextFromSource("""
        package java.lang
        class ClassLoader { fun getResource(name: String): Int = name.length }
        fun getSystemClassLoader(): ClassLoader = ClassLoader()
        fun read(): Int = getSystemClassLoader().getResource("abc")
        """, includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = ["java", "lang", "ClassLoader"].map(ctx.interner.intern)
        let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
        #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
        let factory = try #require(sema.symbols.lookup(fqName: ["java", "lang", "getSystemClassLoader"].map(ctx.interner.intern)))
        let member = try #require(sema.symbols.lookup(fqName: owner + [ctx.interner.intern("getResource")]))
        #expect(sema.symbols.externalLinkName(for: factory) == nil)
        #expect(sema.symbols.externalLinkName(for: member) == nil)
        let kir = try #require(ctx.kir)
        let function = try findKIRFunction(named: "read", in: kir, interner: ctx.interner)
        let calls = function.body.compactMap { instruction -> SymbolID? in
            switch instruction {
            case let .call(symbol, _, _, _, _, _, _, _),
                 let .virtualCall(symbol, _, _, _, _, _, _, _):
                return symbol
            default: return nil
            }
        }
        #expect(calls.contains(factory))
        #expect(calls.contains(member))
    }

    @Test(arguments: StdlibProfile.allCases)
    func bundledResourceLookupsRetainNullableNativeABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/ClassLoader.kt"
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })
        let linkage = [
            "__kk_classloader_getSystemClassLoader": 0,
            "__kk_classloader_getResource": 2,
            "__kk_classloader_getResourceAsStream": 2,
        ]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let input = "classloader-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: input, contents: Data("""
            import java.io.InputStream
            import java.lang.ClassLoader
            import java.lang.getSystemClassLoader

            fun factory(): ClassLoader = getSystemClassLoader()
            fun resource(loader: ClassLoader, name: String): String? = loader.getResource(name = name)
            fun open(loader: ClassLoader, name: String): InputStream? = loader.getResourceAsStream(name = name)
            fun read(stream: InputStream): Int = stream.read()
            """.utf8))
            if bundled {
                _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeClassLoaderSourceOwnership", inputs: [input],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            if !bundled && !target.isWasm {
                try runSema(ctx)
                #expect(ctx.diagnostics.hasError)
                let sema = try #require(ctx.sema)
                let owner = ["java", "lang", "ClassLoader"].map(ctx.interner.intern)
                #expect(sema.symbols.lookupNominal(fqName: owner) == nil)
                let factory = ["java", "lang", "getSystemClassLoader"].map(ctx.interner.intern)
                #expect(sema.symbols.lookupAll(fqName: factory).isEmpty)
                continue
            }
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let ownerName = ["java", "lang", "ClassLoader"].map(ctx.interner.intern)
            let owners = sema.symbols.lookupAll(fqName: ownerName)
            #expect(owners.count == 1)
            let owner = try #require(owners.first)
            #expect(sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern("<init>")]).allSatisfy {
                sema.symbols.symbol($0)?.visibility == .private
            })

            var seen: Set<String> = []
            var virtualReads = 0
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for call in function.body {
                    if case let .virtualCall(symbol, _, _, arguments, _, canThrow, _, _) = call,
                       let method = symbol.flatMap(sema.symbols.symbol),
                       method.fqName.map(ctx.interner.resolve) == ["java", "io", "InputStream", "read"]
                    {
                        #expect(arguments.isEmpty)
                        #expect(canThrow)
                        virtualReads += 1
                    }
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = call,
                          let arity = linkage[ctx.interner.resolve(name)]
                    else { continue }
                    let inserted = seen.insert(ctx.interner.resolve(name)).inserted
                    #expect(inserted)
                    #expect(arguments.count == arity)
                    #expect(!canThrow)
                    let method = try #require(symbol.flatMap(sema.symbols.symbol))
                    #expect(method.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
                    let signature = try #require(sema.symbols.functionSignature(for: method.id))
                    if arity == 0 {
                        #expect(method.fqName.map(ctx.interner.resolve) == ["java", "lang", "getSystemClassLoader"])
                        #expect(sema.types.kind(of: signature.returnType) == .classType(ClassType(
                            classSymbol: owner, args: [], nullability: .nonNull
                        )))
                    } else {
                        #expect(sema.symbols.parentSymbol(for: method.id) == owner)
                        #expect(sema.types.nullability(of: signature.returnType) == .nullable)
                    }
                }
            }
            #expect(seen == Set(linkage.keys))
            #expect(virtualReads == 1)

            if bundled {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let members = decoded.filter { $0.externalLinkName.map { linkage[$0] != nil } == true }
                #expect(members.count == linkage.count)
                #expect(Set(members.compactMap(\.externalLinkName)) == Set(linkage.keys))
            }
        }
    }
}
