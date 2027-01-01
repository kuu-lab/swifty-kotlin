@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct NativePlatformOwnershipTests {
    private let names = ["Platform", "OsFamily", "CpuArchitecture", "MemoryModel"]

    @Test
    func nativePlatformTypesRequireStdlib() throws {
        let ctx = try NativeStdlibOwnershipMode.none.context(for: "class Ordinary")
        let sema = try #require(ctx.sema)
        for name in names {
            let fqName = ["kotlin", "native", name].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        }
    }

    @Test(arguments: NativeStdlibOwnershipMode.sourceBackedCases)
    func nativePlatformAndEnumMembersComeFromDeclarations(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        @file:Suppress("DEPRECATION")
        import kotlin.native.*

        fun processors(): Int = Platform.getAvailableProcessors()
        fun family(): OsFamily = Platform.osFamily
        fun architecture(): CpuArchitecture = Platform.cpuArchitecture
        fun model(): MemoryModel = Platform.memoryModel
        fun models(): Array<MemoryModel> = MemoryModel.values()
        fun strict(): MemoryModel = MemoryModel.valueOf("STRICT")
        fun entries() = MemoryModel.entries
        """)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let native = ["kotlin", "native"].map(ctx.interner.intern)
        for name in names {
            let fqName = native + [ctx.interner.intern(name)]
            let symbol = try #require(symbols.lookupNominal(fqName: fqName))
            let declaration = try #require(symbols.symbol(symbol))
            #expect(declaration.kind == (name == "Platform" ? .object : .enumClass))
            #expect(symbols.isSourceBackedSymbol(symbol))
            #expect(symbols.isImportedStdlibSymbol(symbol) == (mode == .artifact))
            let annotations = symbols.annotations(for: symbol)
            #expect(annotations.contains { $0.annotationFQName == "kotlin.experimental.ExperimentalNativeApi" })
            if name == "MemoryModel" {
                #expect(annotations.contains {
                    $0.annotationFQName == "kotlin.Deprecated" && $0.arguments.contains {
                        $0.contains("MemoryModel.EXPERIMENTAL")
                    }
                })
            }
        }
        let processors = native + ["Platform", "getAvailableProcessors"].map(ctx.interner.intern)
        let member = try #require(symbols.lookup(fqName: processors))
        #expect(mode.matchesOrigin(of: member, in: ctx))
        let signature = try #require(symbols.functionSignature(for: member))
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.returnType == sema.types.intType)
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

    @Test(arguments: [false, true])
    func userClassLoaderAndFactoryOwnTheirNames(wasm: Bool) throws {
        let path = "UserClassLoader.kt"
        let ctx = makeCompilationContext(inputs: [path], target: wasm ? .wasmWASI : .hostDefault())
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        package java.lang
        class ClassLoader { fun getResource(name: String): Int = name.length }
        fun getSystemClassLoader(): ClassLoader = ClassLoader()
        fun read(): Int = getSystemClassLoader().getResource("abc")
        """.utf8))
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
    func classLoaderDependentsKeepNativeBytesAndOmitUnavailableWasmDeclarations(profile: StdlibProfile) throws {
        let native = try BundledStdlib.collectBundledStdlibSources(profile: profile)
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        for (path, nativeHash, commonMember) in [
            ("__bundled_java/lang/Class.kt", "bfd459451a13959b", "public val canonicalName: String?"),
            ("__bundled_java/lang/Thread.kt", "9e673b315092719d", "priority = parent.priority"),
            ("__bundled_kotlin/concurrent/Thread.kt", "7f480beca69f173d", "if (start) result.start()"),
        ] {
            let nativeFile = try #require(native.first { $0.path == path })
            var hash = StableFNV1a64.Hasher()
            hash.update(bytes: nativeFile.contents)
            #expect(hash.hexString() == nativeHash)
            let wasmFile = try #require(wasm.first { $0.path == path })
            let source = String(decoding: wasmFile.contents, as: UTF8.self)
            #expect(source.contains(commonMember))
            #expect(!source.contains("ClassLoader"))
            #expect(!source.contains("classLoader"))
        }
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
            if !bundled {
                try runSema(ctx)
                #expect(ctx.errorDiagnostics.contains {
                    $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("'ClassLoader'")
                })
                #expect(ctx.errorDiagnostics.contains {
                    $0.code == "KSWIFTK-SEMA-0023" && $0.message.contains("'getSystemClassLoader'")
                })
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

@Suite
struct NativeInputStreamDeclarationTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourcePreservesCompleteInheritedVirtualLayout(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/InputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first { $0.path == sourcePath })
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })
        let missing = """
            @kotlin.internal.KsSymbolName("__kk_input_stream_read_bytes")
            public open external fun read(buffer: kotlin.collections.List<out kotlin.Int>): kotlin.Int
        """
        let text = String(decoding: source.contents, as: UTF8.self)
        let partial = text.replacingOccurrences(of: missing, with: "")
        try #require(partial != text)
        let links = ["__kk_io_stream_to_string", "__kk_input_stream_read", "__kk_input_stream_available_throwing",
            "__kk_input_stream_skip", "__kk_input_stream_read_bytes", "__kk_input_stream_read_bytes",
            "__kk_input_stream_read_range", "__kk_input_stream_readAllBytes", "__kk_input_stream_mark", "__kk_input_stream_reset",
            "__kk_input_stream_mark_supported", "__kk_input_stream_close_throwing", "__kk_input_stream_buffered_default",
            "__kk_input_stream_buffered"]
        let arities = [0, 0, 0, 1, 1, 1, 3, 0, 1, 0, 0, 0, 0, 1]
        var baselineWire: String?
        for (target, mode) in [(TargetTriple.hostDefault(), 0), (.hostDefault(), 1), (.hostDefault(), 2), (.wasmWASI, 0)] {
            let path = "input-stream-base.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.InputStream
            open class UserInput : InputStream() {
                override fun read(): Int = 7
                override fun available(): Int = 1
                override fun skip(count: Int): Int = count
                override fun read(buffer: ByteArray): Int = 0
                override fun read(buffer: ByteArray, offset: Int, length: Int): Int = 0
                override fun readBytes(): ByteArray = ByteArray(0)
                override fun mark(readLimit: Int) {}
                override fun reset() {}
                override fun markSupported(): Boolean = true
                override fun close() {}
                open fun marker(): Int = 123
            }
            fun viaBase(input: InputStream, list: List<Int>, array: ByteArray): Int {
                val a = input.read() + input.available() + input.skip(2)
                val b = input.read(list) + input.read(array) + input.read(array, 0, 1)
                input.readBytes()
                input.mark(2)
                input.reset()
                input.markSupported()
                input.close()
                input.buffered()
                input.buffered(2)
                input.toString()
                return a + b
            }
            """.utf8))
            if mode != 0 {
                _ = manager.addFile(path: sourcePath, contents: mode == 1 ? source.contents : Data(partial.utf8), origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(moduleName: "NativeInputStreamDeclaration", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema), symbols = sema.symbols
            let fq = ["java", "io", "InputStream"].map(ctx.interner.intern)
            let owner = try #require(symbols.lookupNominal(fqName: fq))
            let layout = try #require(symbols.nominalLayout(for: owner))
            #expect(layout.vtableSize == links.count)
            let own = layout.vtableSlots.filter { symbol, _ in
                symbols.symbol(symbol).map { Array($0.fqName.dropLast()) == fq } ?? false
            }
            #expect(own.count == links.count)
            let encoder = MetadataEncoder()
            let wire = encoder.serializeVTableSlots(layout.vtableSlots, symbols: symbols, interner: ctx.interner, mangler: NameMangler(), types: sema.types)
            if let baselineWire { #expect(wire == baselineWire) } else { baselineWire = wire }
            let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
            let lowerer = CallLowerer(driver: driver)
            defer { withExtendedLifetime(driver) {} }
            for (symbol, slot) in own {
                let member = try #require(symbols.symbol(symbol)), signature = try #require(symbols.functionSignature(for: symbol))
                try #require(links.indices.contains(slot))
                #expect(symbols.externalLinkName(for: symbol) == links[slot])
                #expect(member.flags.contains(.openType) == (1...11).contains(slot))
                #expect(signature.parameterTypes.count == arities[slot])
                #expect(lowerer.isJavaIOStreamVirtualBridge(symbol, sema: sema, interner: ctx.interner)
                    == (1...11).contains(slot))
                if mode == 1 { #expect(member.declSite.map { manager.path(of: $0.start.file) } == sourcePath) }
                if slot == 4 {
                    guard case let .classType(list) = sema.types.kind(of: signature.parameterTypes[0]) else {
                        Issue.record("Expected legacy List<out Int> overload"); continue
                    }
                    #expect(list.args == [.out(sema.types.intType)])
                    if mode == 2 { #expect(member.declSite == nil) }
                }
            }
            if mode == 1 {
                let records = encoder.buildRecords(symbols: symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false, includeSyntheticNominalAnchors: true,
                    includePrecomputedStdlibSynthesis: true)
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                #expect(decoded.first { $0.fqName == "java.io.InputStream" }?.vtableSlots == wire)
            }
            let child = try #require(symbols.lookupNominal(fqName: [ctx.interner.intern("UserInput")]))
            let childLayout = try #require(symbols.nominalLayout(for: child))
            let marker = try #require(symbols.lookupAll(fqName: ["UserInput", "marker"].map(ctx.interner.intern)).first)
            #expect(childLayout.vtableSize == links.count + 1)
            #expect(childLayout.vtableSlots[marker] == links.count)
            let childSlots = childLayout.vtableSlots.filter { symbols.parentSymbol(for: $0.key) == child }.values
            #expect(Set(childSlots) == Set([1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 14]))
            let function = try #require(ctx.kir?.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "viaBase" else { return nil }
                return function
            }.first)
            let slots = function.body.compactMap { instruction -> Int? in
                guard case let .virtualCall(_, _, _, _, _, canThrow, _, .vtable(slot)) = instruction else { return nil }
                #expect(canThrow == ![8, 10].contains(slot))
                return slot
            }
            #expect(slots == Array(1...11))

            // Both overloads share one raw ABI link but have distinct typed slots.
            let listMember = try #require(own.first { $0.value == 4 }?.key)
            let bytesMember = try #require(own.first { $0.value == 5 }?.key)
            let listSignature = try #require(symbols.functionSignature(for: listMember))
            let bytesSignature = try #require(symbols.functionSignature(for: bytesMember))
            symbols.setFunctionSignature(bytesSignature, for: listMember)
            symbols.setFunctionSignature(listSignature, for: bytesMember)
            #expect(!lowerer.isJavaIOStreamVirtualBridge(listMember, sema: sema, interner: ctx.interner))
            #expect(!lowerer.isJavaIOStreamVirtualBridge(bytesMember, sema: sema, interner: ctx.interner))
            symbols.setFunctionSignature(listSignature, for: listMember)
            symbols.setFunctionSignature(bytesSignature, for: bytesMember)

            var wrongSlots = layout.vtableSlots
            wrongSlots[listMember] = 5
            wrongSlots.removeValue(forKey: bytesMember)
            symbols.setNominalLayout(NominalLayout(
                objectHeaderWords: layout.objectHeaderWords,
                instanceFieldCount: layout.instanceFieldCount,
                instanceSizeWords: layout.instanceSizeWords,
                fieldOffsets: layout.fieldOffsets,
                vtableSlots: wrongSlots,
                itableSlots: layout.itableSlots,
                vtableSize: layout.vtableSize,
                itableSize: layout.itableSize,
                superClass: layout.superClass,
                pendingRuntimeExternalSlots: layout.pendingRuntimeExternalSlots
            ), for: owner)
            #expect(!lowerer.isJavaIOStreamVirtualBridge(listMember, sema: sema, interner: ctx.interner))
            #expect(!lowerer.isJavaIOStreamVirtualBridge(bytesMember, sema: sema, interner: ctx.interner))
            symbols.setNominalLayout(layout, for: owner)

            symbols.setExternalLinkName("__kk_input_stream_not_a_virtual_member", for: listMember)
            #expect(!lowerer.isJavaIOStreamVirtualBridge(listMember, sema: sema, interner: ctx.interner))
            symbols.setExternalLinkName(links[4], for: listMember)
            #expect(lowerer.isJavaIOStreamVirtualBridge(listMember, sema: sema, interner: ctx.interner))
            #expect(lowerer.isJavaIOStreamVirtualBridge(bytesMember, sema: sema, interner: ctx.interner))
        }
    }
}
