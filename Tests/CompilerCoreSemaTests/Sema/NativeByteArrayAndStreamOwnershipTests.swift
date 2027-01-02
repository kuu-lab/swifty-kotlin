@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct NativeByteArrayDeclarationTests {
    @Test(arguments: [
        "fun get(array: ByteArray) = array.getIntAt(0)",
        "fun set(array: ByteArray) { array.setDoubleAt(0, 1.0) }",
    ])
    func byteArrayAccessorsRequireStdlib(_ source: String) throws {
        try NativeStdlibOwnershipMode.expectUnresolvedWithoutStdlib(source: source)
    }

    @Test(arguments: NativeStdlibOwnershipMode.sourceBackedCases)
    func byteArrayAccessorsKeepTheirDeclarationAndABI(mode: NativeStdlibOwnershipMode) throws {
        let names = ["Byte", "Short", "Int", "Long", "UByte", "UShort", "UInt", "ULong", "Char", "Float", "Double"]
        let body = names.map {
            "    array.set\($0)At(index = 0, value = array.get\($0)At(index = 0))"
        }.joined(separator: "\n")
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class, kotlin.ExperimentalUnsignedTypes::class)
        import kotlin.native.*
        fun probe(array: ByteArray) {
        \(body)
        }
        """
        let ctx = try mode.context(for: source)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let valueTypes = [
            sema.types.byteType, sema.types.shortType, sema.types.intType, sema.types.longType,
            sema.types.ubyteType, sema.types.ushortType, sema.types.uintType, sema.types.ulongType,
            sema.types.charType, sema.types.floatType, sema.types.doubleType,
        ]
        for (name, valueType) in zip(names, valueTypes) {
            for setter in [false, true] {
                let member = (setter ? "set" : "get") + name + "At"
                let calls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(calls.count == 1)
                let call = try #require(calls.first)
                let binding = try #require(sema.bindings.callBinding(for: call))
                let callee = binding.chosenCallee
                let declaration = try #require(symbols.symbol(callee))
                let signature = try #require(symbols.functionSignature(for: callee))
                #expect(declaration.fqName == ["kotlin", "native", member].map(ctx.interner.intern))
                #expect(mode.matchesOrigin(of: callee, in: ctx))
                #expect(symbols.externalLinkName(for: callee) == "kk_native_byteArray_\(member)")
                #expect(signature.receiverType != nil)
                #expect(signature.parameterTypes == (setter ? [sema.types.intType, valueType] : [sema.types.intType]))
                #expect(signature.returnType == (setter ? sema.types.unitType : valueType))
                #expect(!signature.canThrow)
                #expect(symbols.annotations(for: callee).contains {
                    $0.annotationFQName == "kotlin.internal.KsSymbolName"
                })
            }
        }
    }
}

@Suite
struct ByteArrayInputStreamDeclarationTests {
    @Test(arguments: StdlibProfile.allCases)
    func constructorUsesSharedDeclarationOrImplementedWasmBootstrap(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_java/io/ByteArrayInputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasmSource = try #require(BundledStdlib.collectBundledStdlibSources(
            profile: profile, forWasmTarget: true
        ).first { $0.path == sourcePath })
        #expect(wasmSource.contents == source.contents)
        let text = """
        import java.io.ByteArrayInputStream
        fun make(buffer: ByteArray): ByteArrayInputStream? =
            try { ByteArrayInputStream(buffer) } catch (error: Throwable) { null }
        """
        for target in [TargetTriple.hostDefault(), .wasmWASI, .wasmJS] {
            let path = "byte-array-input-stream-consumer.kt"
            for bundled in [false, true] {
                let manager = SourceManager()
                _ = manager.addFile(path: path, contents: Data(text.utf8))
                if bundled {
                    let declaration = target.isWasm ? wasmSource : source
                    _ = manager.addFile(path: declaration.path, contents: declaration.contents, origin: .bundledStdlib)
                }
                let ctx = CompilationContext(options: CompilerOptions(
                    moduleName: "ByteArrayInputStreamDeclaration", inputs: [path],
                    outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                    allowDefaultStdlibLibrary: false, stdlibProfile: profile
                ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
                try runSema(ctx)
                let sema = try #require(ctx.sema)
                let ctorFQName = ["java", "io", "ByteArrayInputStream", "<init>"].map(ctx.interner.intern)
                let constructors = sema.symbols.lookupAll(fqName: ctorFQName)
                    .filter { sema.symbols.symbol($0)?.kind == .constructor }
                if !bundled && !target.isWasm {
                    #expect(ctx.diagnostics.diagnostics.contains {
                        $0.code == "KSWIFTK-SEMA-0023" && $0.message.contains("ByteArrayInputStream")
                    })
                    #expect(constructors.isEmpty)
                    continue
                }

                try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                try #require(constructors.count == 1)
                let constructor = try #require(constructors.first)
                let declaration = try #require(sema.symbols.symbol(constructor))
                #expect(declaration.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
                #expect(sema.symbols.isSyntheticStubSymbol(constructor) == (target.isWasm && !bundled))
                #expect(sema.symbols.externalLinkName(for: constructor) == "__kk_bytearrayinputstream_new")

                try BuildKIRPhase().run(ctx)
                try LoweringPhase().run(ctx)
                let kir = try #require(ctx.kir)
                let make = try findKIRFunction(named: "make", in: kir, interner: ctx.interner)
                let calls = make.body.filter { instruction in
                    guard case let .call(symbol, callee, arguments, _, canThrow, thrownResult, _, _) = instruction,
                          symbol == constructor, ctx.interner.resolve(callee) == "__kk_bytearrayinputstream_new" else { return false }
                    #expect(arguments.count == 1)
                    #expect(canThrow && thrownResult != nil)
                    return true
                }
                #expect(calls.count == 1)
            }
        }
    }
}

@Suite
struct NativeByteArrayOutputStreamSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func nativeBufferMembersKeepRuntimeABIAndInheritedDispatch(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_java/io/ByteArrayOutputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let rootSource = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == "__bundled_native/OutputStream.kt"
        })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        let wasmSource = try #require(wasmSources.first { $0.path == sourcePath })
        #expect(wasmSource.contents == source.contents)
        #expect(!wasmSources.contains { $0.path == rootSource.path })
        #expect(!wasmSources.contains { $0.path == "__bundled_native/ByteArrayOutputStream.kt" })
        let linkage = [
            "__kk_bytearray_output_stream_new_default": 0,
            "__kk_bytearray_output_stream_new": 1,
            "__kk_bytearray_output_stream_to_byte_array": 1,
            "__kk_bytearray_output_stream_reset": 1,
            "__kk_bytearray_output_stream_size": 1,
            "__kk_bytearray_output_stream_to_string": 1,
        ]
        var baselineThrowability: [String: Bool] = [:]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false), (.wasmWASI, true)] {
            let path = "output-stream-consumer.kt"
            let manager = SourceManager()
            if bundled {
                let files = target.isWasm ? [wasmSource] : [source, rootSource]
                for file in files.sorted(by: { $0.path < $1.path }) {
                    _ = manager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
                }
            }
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.ByteArrayOutputStream
            import java.io.OutputStream

            fun defaults(): ByteArrayOutputStream = ByteArrayOutputStream()
            fun capacity(size: Int): ByteArrayOutputStream? =
                try { ByteArrayOutputStream(size = size) } catch (error: Throwable) { null }
            fun snapshot(stream: ByteArrayOutputStream): ByteArray = stream.toByteArray()
            fun reset(stream: ByteArrayOutputStream): Unit = stream.reset()
            fun size(stream: ByteArrayOutputStream): Int = stream.size()
            fun text(stream: ByteArrayOutputStream): String = stream.toString()
            fun viaBase(stream: OutputStream) {
                stream.write(65)
                stream.flush()
                stream.close()
            }
            """.utf8))
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeByteArrayOutputStreamSourceOwnership", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let ownerName = ["java", "io", "ByteArrayOutputStream"].map(ctx.interner.intern)
            let owners = sema.symbols.lookupAll(fqName: ownerName)
            #expect(owners.count == 1)
            let owner = try #require(owners.first)
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            let description = try #require(sema.symbols.children(of: owner).first {
                sema.symbols.externalLinkName(for: $0) == "__kk_bytearray_output_stream_to_string"
            })
            #expect(layout.vtableSlots[description] == (bundled ? 0 : 12))
            #expect(layout.vtableSize == (bundled ? 12 : 13))
            for (offset, link) in ["__kk_bytearray_output_stream_to_byte_array", "__kk_bytearray_output_stream_reset",
                                   "__kk_bytearray_output_stream_size"].enumerated() {
                let member = try #require(sema.symbols.children(of: owner).first { sema.symbols.externalLinkName(for: $0) == link })
                #expect(layout.vtableSlots[member] == 9 + offset)
            }
            var throwability: [String: Bool] = [:]
            var baseDispatch: [String: Int] = [:]
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    if case let .virtualCall(symbol, _, _, arguments, _, canThrow, _, _) = instruction,
                       ctx.interner.resolve(function.name) == "viaBase",
                       let member = symbol.flatMap(sema.symbols.symbol),
                       Array(member.fqName.dropLast()).map(ctx.interner.resolve) == ["java", "io", "OutputStream"]
                    {
                        #expect(canThrow)
                        baseDispatch[ctx.interner.resolve(member.name)] = arguments.count
                    }
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction,
                          let arity = linkage[ctx.interner.resolve(name)]
                    else { continue }
                    let label = ctx.interner.resolve(name)
                    let previous = throwability.updateValue(canThrow, forKey: label)
                    #expect(previous == nil)
                    #expect(arguments.count == arity)
                    let member = try #require(symbol.flatMap(sema.symbols.symbol))
                    #expect(sema.symbols.parentSymbol(for: member.id) == owner)
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
                }
            }
            #expect(baseDispatch == ["write": 1, "flush": 0, "close": 0])
            #expect(throwability.count == linkage.count)
            if bundled || target.isWasm {
                #expect(throwability == baselineThrowability)
            } else {
                baselineThrowability = throwability
            }

            // ABI lowering, not the initial factory call, inserts the sized
            // constructor's explicit exception result in a protected region.
            try LoweringPhase().run(ctx)
            let lowered = try #require(ctx.kir)
            let sizedCalls = lowered.arena.declarations.flatMap { declaration -> [KIRInstruction] in
                guard case let .function(function) = declaration, ctx.interner.resolve(function.name) == "capacity"
                else { return [] }
                return function.body.filter {
                    guard case let .call(_, name, _, _, canThrow, thrownResult, _, _) = $0 else { return false }
                    return ctx.interner.resolve(name) == "__kk_bytearray_output_stream_new" && canThrow && thrownResult != nil
                }
            }
            #expect(sizedCalls.count == 1)

            if bundled {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let members = decoded.filter { $0.fqName.hasPrefix("java.io.ByteArrayOutputStream.") }
                #expect(Set(members.compactMap(\.externalLinkName)) == Set(linkage.keys))
            }
        }
    }
}

@Suite
struct NativeSequenceInputStreamSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func nativeSequenceStreamKeepsTypedDispatchAndExceptionABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/SequenceInputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasmSources.contains { $0.path == sourcePath })
        let linkage = [
            "__kk_sequence_input_stream_new": 2,
            "__kk_sequence_input_stream_read": 1,
            "__kk_sequence_input_stream_available_throwing": 1,
            "__kk_sequence_input_stream_close_throwing": 1,
        ]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "sequence-stream-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.InputStream
            import java.io.SequenceInputStream

            fun make(first: InputStream, second: InputStream): SequenceInputStream =
                SequenceInputStream(first = first, second = second)
            fun next(stream: SequenceInputStream): Int = stream.read()
            fun ready(stream: SequenceInputStream): Int = stream.available()
            fun close(stream: SequenceInputStream): Unit = stream.close()
            fun viaBase(stream: InputStream): Int = stream.read()
            """.utf8))
            if bundled {
                _ = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeSequenceInputStreamSourceOwnership", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            if !bundled {
                try runSema(ctx)
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.severity == .error && $0.message.contains("SequenceInputStream")
                })
                let sema = try #require(ctx.sema)
                let ownerName = ["java", "io", "SequenceInputStream"].map(ctx.interner.intern)
                #expect(sema.symbols.lookupNominal(fqName: ownerName) == nil)
                continue
            }

            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let ownerName = ["java", "io", "SequenceInputStream"].map(ctx.interner.intern)
            let owners = sema.symbols.lookupAll(fqName: ownerName)
            #expect(owners.count == 1)
            let owner = try #require(owners.first)
            var throwability: [String: Bool] = [:]
            var baseReads = 0
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    if case let .virtualCall(symbol, _, _, arguments, _, canThrow, _, _) = instruction,
                       ctx.interner.resolve(function.name) == "viaBase",
                       let member = symbol.flatMap(sema.symbols.symbol),
                       member.fqName.map(ctx.interner.resolve) == ["java", "io", "InputStream", "read"]
                    {
                        #expect(arguments.isEmpty)
                        #expect(canThrow)
                        baseReads += 1
                    }
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction,
                          let arity = linkage[ctx.interner.resolve(name)]
                    else { continue }
                    let label = ctx.interner.resolve(name)
                    let previous = throwability.updateValue(canThrow, forKey: label)
                    #expect(previous == nil)
                    #expect(arguments.count == arity)
                    let member = try #require(symbol.flatMap(sema.symbols.symbol))
                    #expect(sema.symbols.parentSymbol(for: member.id) == owner)
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == sourcePath)
                }
            }
            #expect(baseReads == 1)
            #expect(throwability.count == linkage.count)
            #expect(throwability["__kk_sequence_input_stream_read"] == true)
            #expect(throwability["__kk_sequence_input_stream_available_throwing"] == true)
            #expect(throwability["__kk_sequence_input_stream_close_throwing"] == true)
            #expect(throwability["__kk_sequence_input_stream_new"] == false)

            do {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let members = decoded.filter { $0.fqName.hasPrefix("java.io.SequenceInputStream.") }
                #expect(Set(members.compactMap(\.externalLinkName)) == Set(linkage.keys))
            }
        }
    }
    @Test
    func userSequenceInputStreamIsAnOrdinaryDeclaration() throws {
        let ctx = makeContextFromSource("""
        package java.io
        class SequenceInputStream {
            fun read(): Int = 42
        }
        fun readOwn(): Int = SequenceInputStream().read()
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ownerName = ["java", "io", "SequenceInputStream"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerName))
        let read = try #require(sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern("read")]).first)
        #expect(sema.symbols.parentSymbol(for: read) == owner)
        #expect(!sema.symbols.isSyntheticStubSymbol(read))
        #expect(sema.symbols.externalLinkName(for: read) == nil)
    }

}

@Suite
struct InputStreamCopyToSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceOwnsCopyWithRealDefaultAndCheckedABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/kotlin/io/InputStreamCopyTo.kt"
        let constantPath = "__bundled_kotlin/io/Buffer.kt"
        let native = try BundledStdlib.collectBundledStdlibSources(profile: profile)
        let sources = native.filter { $0.path == sourcePath || $0.path == constantPath }
        try #require(sources.count == 2)
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "copy-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.InputStream
            import java.io.OutputStream
            import kotlin.io.copyTo
            fun omitted(input: InputStream, output: OutputStream): Long = input.copyTo(output)
            fun named(input: InputStream, output: OutputStream): Long = input.copyTo(out = output, bufferSize = 3)
            fun explicit(input: InputStream, output: OutputStream): Long = input.copyTo(output, 2)
            """.utf8))
            if bundled {
                for source in sources {
                    _ = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
                }
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "InputStreamCopyToOwnership", inputs: [path], outputPath: "unused.o",
                emit: .object, target: target, includeStdlib: false, allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let input = try #require(sema.symbols.lookup(fqName: ["java", "io", "InputStream"].map(ctx.interner.intern)))
            let output = try #require(sema.symbols.lookup(fqName: ["java", "io", "OutputStream"].map(ctx.interner.intern)))
            let inputType = try #require(sema.symbols.propertyType(for: input))
            let outputType = try #require(sema.symbols.propertyType(for: output))
            let overloads = sema.symbols.lookupAll(fqName: ["kotlin", "io", "copyTo"].map(ctx.interner.intern)).filter {
                sema.symbols.functionSignature(for: $0)?.receiverType == inputType
            }
            try #require(overloads.count == 1)
            let owner = try #require(overloads.first)
            let declaration = try #require(sema.symbols.symbol(owner))
            let signature = try #require(sema.symbols.functionSignature(for: owner))
            #expect(signature.parameterTypes == [outputType, sema.types.intType])
            #expect(signature.returnType == sema.types.longType)
            #expect(signature.valueParameterHasDefaultValues == [false, true])
            #expect(declaration.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
            let calls = memberCallExprIDs(named: "copyTo", in: ast, interner: ctx.interner).filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 3)
            for call in calls {
                #expect(sema.bindings.callBinding(for: call)?.chosenCallee == owner)
            }
            try LoweringPhase().run(ctx)
            let module = try #require(ctx.kir)
            let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration else { return nil }
                return function
            }
            let linkedCalls = functions.flatMap(\.body).compactMap { instruction -> (arguments: [KIRExprID], thrown: Bool)? in
                guard case let .call(_, name, arguments, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(name) == "__kk_input_stream_copyTo" else { return nil }
                return (arguments, canThrow)
            }
            #expect(linkedCalls.count == (bundled ? 1 : 3))
            #expect(linkedCalls.allSatisfy { $0.arguments.count == 3 && $0.thrown })
            if !target.isWasm {
                for function in functions {
                    for instruction in function.body {
                        guard case let .call(_, name, _, result?, _, _, _, _) = instruction,
                              ctx.interner.resolve(name) == "__kk_input_stream_copyTo" else { continue }
                        #expect(function.body.contains { next in
                            guard case let .call(_, callee, arguments, _, _, _, _, _) = next else { return false }
                            return ctx.interner.resolve(callee) == "__kk_unbox_long_static" && arguments == [result]
                        })
                    }
                }
            }
            if bundled {
                let constant = try #require(sema.symbols.lookup(fqName: ["kotlin", "io", "DEFAULT_BUFFER_SIZE"].map(ctx.interner.intern)))
                #expect(sema.symbols.constValueExprKind(for: constant) == .intLiteral(8192))
                let defaultStub = SyntheticSymbolScheme.defaultStubSymbol(for: owner)
                let defaults = functions.filter { $0.symbol == defaultStub || ctx.interner.resolve($0.name) == "omitted" }.flatMap(\.body)
                #expect(defaults.contains { instruction in
                    if case .constValue(_, .intLiteral(8192)) = instruction { return true }
                    if case let .loadGlobal(_, symbol) = instruction { return symbol == constant }
                    return false
                })
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false)
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let publicRecords = decoded.filter { $0.fqName == "kotlin.io.copyTo" }
                #expect(publicRecords.count == 1)
                #expect(publicRecords.first?.receiverOwnerFQName == "java.io.InputStream")
                #expect(publicRecords.first?.valueParameterHasDefaultValues == [false, true])
            }
        }
    }
}


@Suite
struct NativeOutputStreamDeclarationTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceAndBootstrapPreserveExistingNominalSlots(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/OutputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })

        let links = [
            "__kk_io_stream_to_string",
            "__kk_output_stream_write_byte",
            "__kk_output_stream_write_bytes",
            "__kk_output_stream_write_bytes",
            "__kk_output_stream_write_range",
            "__kk_output_stream_flush",
            "__kk_output_stream_close_throwing",
            "__kk_output_stream_buffered",
            "__kk_output_stream_buffered_sized",
        ]
        let authored = try #require(String(data: source.contents, encoding: .utf8))
        let writeList = """
            @kotlin.internal.KsSymbolName("__kk_output_stream_write_bytes")
            public open external fun write(buffer: kotlin.collections.List<out kotlin.Int>): kotlin.Unit
        """
        let writeBytes = """
            @kotlin.internal.KsSymbolName("__kk_output_stream_write_bytes")
            public open external fun write(buffer: kotlin.ByteArray): kotlin.Unit
        """
        try #require(authored.contains(writeList))
        try #require(authored.contains(writeBytes))
        var baselineWire: String?
        let modes: [(target: TargetTriple, contents: Data?, missing: Set<Int>)] = [
            (.hostDefault(), nil, []),
            (.hostDefault(), source.contents, []),
            (.hostDefault(), Data(authored.replacingOccurrences(of: writeList, with: "").utf8), [2]),
            (.hostDefault(), Data(authored.replacingOccurrences(of: writeBytes, with: "").utf8), [3]),
            (.wasmWASI, nil, []),
        ]
        for (target, contents, missing) in modes {
            let bundled = contents != nil
            let path = "output-stream-base.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.OutputStream
            open class CustomOutput : OutputStream() {
                override fun write(value: Int) {}
                override fun write(buffer: ByteArray) {}
                override fun write(buffer: ByteArray, offset: Int, length: Int) {}
                override fun flush() {}
                override fun close() {}
                open fun marker(): Int = 123
            }
            fun viaBase(stream: OutputStream, bytes: ByteArray, values: List<Int>) {
                stream.write(65)
                stream.write(values)
                stream.write(bytes)
                stream.write(bytes, 0, 1)
                stream.flush()
                stream.close()
            }
            fun description(stream: OutputStream): String = stream.toString()
            fun buffered(stream: OutputStream): OutputStream = stream.buffered(8)
            """.utf8))
            if let contents {
                _ = manager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeOutputStreamDeclaration", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let symbols = sema.symbols
            let fq = ["java", "io", "OutputStream"].map(ctx.interner.intern)
            let owner = try #require(symbols.lookupNominal(fqName: fq))
            let layout = try #require(symbols.nominalLayout(for: owner))
            #expect(layout.vtableSize == links.count)
            let own = layout.vtableSlots.filter { symbol, _ in
                symbols.symbol(symbol).map { Array($0.fqName.dropLast()) == fq } ?? false
            }
            #expect(own.count == links.count)
            let encoder = MetadataEncoder()
            let wire = encoder.serializeVTableSlots(
                layout.vtableSlots, symbols: symbols, interner: ctx.interner,
                mangler: NameMangler(), types: sema.types
            )
            if let baselineWire {
                #expect(wire == baselineWire)
            } else {
                baselineWire = wire
            }
            if bundled && missing.isEmpty {
                let records = encoder.buildRecords(
                    symbols: symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false,
                    includeSyntheticNominalAnchors: true, includePrecomputedStdlibSynthesis: true
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let record = try #require(decoded.first { $0.fqName == "java.io.OutputStream" })
                #expect(record.vtableSlots == wire)
            }
            let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
            let lowerer = CallLowerer(driver: driver)
            defer { withExtendedLifetime(driver) {} }
            for (symbol, slot) in own {
                let member = try #require(symbols.symbol(symbol))
                let signature = try #require(symbols.functionSignature(for: symbol))
                try #require(links.indices.contains(slot))
                #expect(symbols.externalLinkName(for: symbol) == links[slot])
                #expect(member.declSite.map { manager.path(of: $0.start.file) }
                    == (bundled && !missing.contains(slot) ? source.path : nil))
                #expect(member.flags.contains(.openType) == ((1...6).contains(slot) || (slot == 0 && bundled)))
                #expect(signature.parameterTypes.count == [0, 1, 1, 1, 3, 0, 0, 0, 1][slot])
                #expect(lowerer.isJavaIOStreamVirtualBridge(symbol, sema: sema, interner: ctx.interner)
                    == ((1...6).contains(slot) || (slot == 0 && bundled)))
                if slot == 2 {
                    guard case let .classType(list) = sema.types.kind(of: signature.parameterTypes[0]) else {
                        Issue.record("Expected legacy List<out Int> overload")
                        continue
                    }
                    #expect(list.args == [.out(sema.types.intType)])
                }
            }
            let custom = try #require(symbols.lookupNominal(fqName: [ctx.interner.intern("CustomOutput")]))
            let customLayout = try #require(symbols.nominalLayout(for: custom))
            #expect(customLayout.vtableSize == links.count + 1)
            let marker = try #require(symbols.lookupAll(fqName: ["CustomOutput", "marker"].map(ctx.interner.intern)).first)
            #expect(customLayout.vtableSlots[marker] == links.count)

            let module = try #require(ctx.kir)
            let viaBase = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry,
                      ctx.interner.resolve(function.name) == "viaBase" else { return nil }
                return function
            }.first)
            var usedSlots: [Int] = []
            for instruction in viaBase.body {
                if case let .virtualCall(symbol, _, _, _, _, canThrow, _, .vtable(slot)) = instruction,
                   let member = symbol.flatMap(symbols.symbol), Array(member.fqName.dropLast()) == fq {
                    #expect(canThrow)
                    usedSlots.append(slot)
                }
            }
            #expect(usedSlots == Array(1...6))

            // These are the actual typed rows from the completed KIR fixture,
            // not fabricated source declarations. The raw link alone cannot
            // distinguish their two different nominal slots.
            let listMember = try #require(own.first { $0.value == 2 }?.key)
            let bytesMember = try #require(own.first { $0.value == 3 }?.key)
            let listSignature = try #require(symbols.functionSignature(for: listMember))
            let bytesSignature = try #require(symbols.functionSignature(for: bytesMember))
            symbols.setFunctionSignature(bytesSignature, for: listMember)
            symbols.setFunctionSignature(listSignature, for: bytesMember)
            #expect(!lowerer.isJavaIOStreamVirtualBridge(listMember, sema: sema, interner: ctx.interner))
            #expect(!lowerer.isJavaIOStreamVirtualBridge(bytesMember, sema: sema, interner: ctx.interner))
            symbols.setFunctionSignature(listSignature, for: listMember)
            symbols.setFunctionSignature(bytesSignature, for: bytesMember)

            var wrongSlots = layout.vtableSlots
            wrongSlots[listMember] = 3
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

            symbols.setExternalLinkName("__kk_output_stream_not_a_virtual_member", for: listMember)
            #expect(!lowerer.isJavaIOStreamVirtualBridge(listMember, sema: sema, interner: ctx.interner))
            symbols.setExternalLinkName(links[2], for: listMember)
            #expect(lowerer.isJavaIOStreamVirtualBridge(listMember, sema: sema, interner: ctx.interner))
            #expect(lowerer.isJavaIOStreamVirtualBridge(bytesMember, sema: sema, interner: ctx.interner))
        }
    }
}
