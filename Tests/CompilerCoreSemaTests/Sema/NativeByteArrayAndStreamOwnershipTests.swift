@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct NativeByteArrayDeclarationTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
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
                if mode != .none {
                    #expect(symbols.annotations(for: callee).contains {
                        $0.annotationFQName == "kotlin.internal.KsSymbolName"
                    })
                }
            }
        }
    }
}

@Suite
struct ByteArrayInputStreamDeclarationTests {
    @Test(arguments: StdlibProfile.allCases)
    func constructorUsesNativeDeclarationOrImplementedWasmBootstrap(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/ByteArrayInputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        #expect(try !BundledStdlib.collectBundledStdlibSources(
            profile: profile, forWasmTarget: true
        ).contains { $0.path == sourcePath })
        let text = """
        import java.io.ByteArrayInputStream
        fun make(buffer: ByteArray): ByteArrayInputStream? =
            try { ByteArrayInputStream(buffer) } catch (error: Throwable) { null }
        """
        for target in [TargetTriple.hostDefault(), .wasmWASI] {
            let path = "byte-array-input-stream-consumer.kt"
            for bundled in (target.isWasm ? [false] : [false, true]) {
                let manager = SourceManager()
                _ = manager.addFile(path: path, contents: Data(text.utf8))
                if bundled {
                    _ = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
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
                #expect(sema.symbols.isSyntheticStubSymbol(constructor) == target.isWasm)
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
        let sourcePath = "__bundled_native/ByteArrayOutputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasmSources.contains { $0.path == sourcePath })
        let linkage = [
            "__kk_bytearray_output_stream_new_default": 0,
            "__kk_bytearray_output_stream_new": 1,
            "__kk_bytearray_output_stream_to_byte_array": 1,
            "__kk_bytearray_output_stream_reset": 1,
            "__kk_bytearray_output_stream_size": 1,
            "__kk_bytearray_output_stream_to_string": 1,
        ]
        var baselineThrowability: [String: Bool] = [:]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "output-stream-consumer.kt"
            let manager = SourceManager()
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
            if bundled {
                _ = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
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
                    let sourceOwned = bundled && label != "__kk_bytearray_output_stream_to_string"
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == (sourceOwned ? sourcePath : nil))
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
                #expect(Set(members.compactMap(\.externalLinkName)) == Set(linkage.keys).subtracting(["__kk_bytearray_output_stream_to_string"]))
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
        var baselineThrowability: [String: Bool] = [:]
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
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
                }
            }
            #expect(baseReads == 1)
            #expect(throwability.count == linkage.count)
            #expect(throwability["__kk_sequence_input_stream_read"] == true)
            #expect(throwability["__kk_sequence_input_stream_available_throwing"] == true)
            #expect(throwability["__kk_sequence_input_stream_close_throwing"] == true)
            if bundled || target.isWasm {
                #expect(throwability == baselineThrowability)
            } else {
                baselineThrowability = throwability
            }

            if bundled {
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
}
