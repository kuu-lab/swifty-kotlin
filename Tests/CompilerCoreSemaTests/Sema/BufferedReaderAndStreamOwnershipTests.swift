@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct BufferedReaderForEachLineOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func normalResolutionSelectsOneDeclarationAndRetainsTheThrowingBridge(profile: StdlibProfile) throws {
        let ownerPath = "__bundled_java/io/BufferedReader.kt"
        let bundledPaths = Set([ownerPath, "__bundled_kotlin/internal/Annotations.kt"])
        let bundled = try BundledStdlib.collectBundledStdlibSources(profile: profile)
            .filter { bundledPaths.contains($0.path) }
        #expect(Set(bundled.map(\.path)) == bundledPaths)

        for (target, inputs) in [
            (TargetTriple.hostDefault(), []), (.hostDefault(), bundled),
            (.wasmWASI, []), (.wasmWASI, bundled),
        ] {
            let path = "reader-lines.kt"
            let sources = SourceManager()
            _ = sources.addFile(path: path, contents: Data("""
            import java.io.BufferedReader

            fun visit(reader: BufferedReader?, action: (String) -> Unit): Unit? =
                reader?.forEachLine(action = action)
            """.utf8))
            for input in inputs {
                _ = sources.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "BufferedReaderForEachLineOwnership", inputs: [path], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try LoadSourcesPhase().run(ctx)
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)
            try BuildASTPhase().run(ctx)
            try SemaPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .safeMemberCall(_, name, _, _, range)? = ast.arena.expr(id),
                      ctx.sourceManager.path(of: range.start.file) == path,
                      ctx.interner.resolve(name) == "forEachLine"
                else { return nil }
                return id
            }
            try #require(calls.count == 1)
            let binding = try #require(sema.bindings.callBinding(for: calls[0]))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["java", "io", "BufferedReader", "forEachLine"])
            #expect(symbol.declSite.map { sources.path(of: $0.start.file) } == (inputs.isEmpty ? nil : ownerPath))
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == "__kk_buffered_reader_forEachLine")
            #expect(sema.symbols.lookupAll(fqName: symbol.fqName).count == 1)
        }
    }
}

@Suite
struct BufferedReaderSourceOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func closeAndQueriesKeepTheirContracts(mode: NativeStdlibOwnershipMode) throws {
        var source = """
        import java.io.BufferedReader
        fun closeDirectly(reader: BufferedReader): Unit = reader.close()
        fun line(reader: BufferedReader): String? = reader.readLine()
        fun ready(reader: BufferedReader): Boolean = reader.ready()
        """
        if mode != .none {
            source += """

            fun lines(reader: BufferedReader): List<out String> = reader.readLines()
            fun entries(reader: BufferedReader): Iterator<out String> = reader.iterator()
            fun count(reader: BufferedReader): Int {
                var total = 0
                for (line in reader) total += line.length
                return total
            }
            """
        }
        let ctx = try mode.context(for: source)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let reader = try #require(ctx.symbol("java.io.BufferedReader"))
        var cases = [
            ("close", "__kk_buffered_reader_close", sema.types.unitType),
            ("readLine", "__kk_buffered_reader_readLine", sema.types.makeNullable(sema.types.stringType)),
            ("ready", "__kk_buffered_reader_ready", sema.types.booleanType),
        ]
        let conveniences = [
            ("readLines", "__kk_buffered_reader_readLines", "List"),
            ("iterator", "__kk_buffered_reader_iterator", "Iterator"),
        ]
        for (member, link, type) in conveniences {
            let fqName = ["java", "io", "BufferedReader", member].map(ctx.interner.intern)
            if mode == .none {
                #expect(symbols.lookupAll(fqName: fqName).isEmpty)
            } else {
                let owner = try #require(ctx.symbol("kotlin.collections.\(type)"))
                let result = sema.types.make(.classType(ClassType(
                    classSymbol: owner, args: [.out(sema.types.stringType)], nullability: .nonNull
                )))
                cases.append((member, link, result))
            }
        }
        for (member, linkName, resultType) in cases {
            let calls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = binding.chosenCallee
            let declaration = try #require(symbols.symbol(callee))
            let signature = try #require(symbols.functionSignature(for: callee))
            #expect(declaration.fqName == ["java", "io", "BufferedReader", member].map(ctx.interner.intern))
            #expect(symbols.parentSymbol(for: callee) == reader)
            #expect(symbols.externalLinkName(for: callee) == linkName)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == resultType)
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            if mode != .none {
                #expect(symbols.annotations(for: callee).contains {
                    $0.annotationFQName == "kotlin.internal.KsSymbolName"
                })
            }
            if member == "iterator" {
                #expect(declaration.flags.contains(.operatorFunction))
            }
            if member != "close" {
                #expect(!declaration.flags.contains(.openType))
            }
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("BufferedReader.\(member)")
            })
        }
    }
}

@Suite
struct BufferedStreamSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func scalarMembersPreserveDirectAndBaseDispatch(profile: StdlibProfile) throws {
        let pathByLink = [
            "__kk_buffered_reader_read": "__bundled_java/io/BufferedReader.kt",
            "__kk_buffered_writer_new_line": "__bundled_java/io/BufferedWriter.kt",
        ]
        let conveniencePathByLink = [
            "__kk_buffered_reader_readLines": "__bundled_java/io/BufferedReader.kt",
            "__kk_buffered_reader_iterator": "__bundled_java/io/BufferedReader.kt",
        ]
        let allPathByLink = pathByLink.merging(conveniencePathByLink) { original, _ in original }
        let selectedPaths = Set(pathByLink.values)
        let source = try BundledStdlib.collectBundledStdlibSources(profile: profile).filter { selectedPaths.contains($0.path) }
        try #require(Set(source.map(\.path)) == selectedPaths)
        let wasmSource = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
            .filter { selectedPaths.contains($0.path) }
        var baseCalls: [String: Bool] = [:]
        for (target, sources) in [
            (TargetTriple.hostDefault(), []), (.hostDefault(), source),
            (.wasmWASI, []), (.wasmWASI, wasmSource),
        ] {
            let path = "buffered-stream-consumer.kt"
            let manager = SourceManager()
            var consumer = """
            import java.io.BufferedReader
            import java.io.BufferedWriter
            import java.io.Reader
            import java.io.Writer

            fun one(reader: BufferedReader): Int = reader.read()
            fun line(writer: BufferedWriter): Boolean =
                try { writer.newLine(); true } catch (problem: Throwable) { false }
            fun expert(reader: Reader, buffer: CharArray): Int = reader.read(buffer, 0, 1)
            fun flush(writer: Writer): Unit = writer.flush()
            """
            if !sources.isEmpty {
                consumer += """

                fun lines(reader: BufferedReader): List<out String> = reader.readLines()
                fun entries(reader: BufferedReader): Iterator<out String> = reader.iterator()
                """
            }
            _ = manager.addFile(path: path, contents: Data(consumer.utf8))
            for input in sources {
                _ = manager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "BufferedStreamSourceOwnership", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            var directCalls: [String: Bool] = [:]
            var baseFlushes = 0
            var baseReads = 0
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    if case let .virtualCall(symbol, _, _, arguments, _, canThrow, _, _) = instruction,
                       let member = symbol.flatMap(sema.symbols.symbol),
                       member.fqName.map(ctx.interner.resolve) == ["java", "io", "Writer", "flush"]
                    {
                        #expect(canThrow)
                        #expect(arguments.isEmpty)
                        baseFlushes += 1
                    }
                    if case let .call(_, name, arguments, _, _, _, _, _) = instruction,
                       ctx.interner.resolve(function.name) == "expert",
                       ctx.interner.resolve(name) == "__kk_reader_read_range"
                    {
                        // Reader range reads use a direct bridge; the runtime
                        // dispatches to the concrete Reader as needed.
                        #expect(arguments.count == 4)
                        baseReads += 1
                    }
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction,
                          let ownerFile = allPathByLink[ctx.interner.resolve(name)]
                    else { continue }
                    let previous = directCalls.updateValue(canThrow, forKey: ctx.interner.resolve(name))
                    #expect(previous == nil)
                    #expect(arguments.count == 1)
                    let member = try #require(symbol.flatMap(sema.symbols.symbol))
                    let owner = ownerFile.hasSuffix("BufferedReader.kt") ? "BufferedReader" : "BufferedWriter"
                    #expect(Array(member.fqName.dropLast()).map(ctx.interner.resolve) == ["java", "io", owner])
                    let expectedOrigin = sources.contains { $0.path == ownerFile } ? ownerFile : nil
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == expectedOrigin)
                }
            }
            let expectedLinks = sources.isEmpty ? Set(pathByLink.keys) : Set(allPathByLink.keys)
            #expect(Set(directCalls.keys) == expectedLinks)
            #expect(baseFlushes == 1)
            #expect(baseReads == 1)
            if sources.isEmpty {
                baseCalls = directCalls
                // Existing bare registration path: every individually declared
                // class retains its own nominal type and cached package parent.
                for names in [
                    ["java", "io", "File"],
                    ["java", "lang", "ClassLoader"],
                    ["java", "io", "BufferedInputStream"],
                    ["kotlin", "text", "Charset"],
                ] {
                    let fqName = names.map(ctx.interner.intern)
                    let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
                    let info = try #require(sema.symbols.symbol(owner))
                    #expect(info.kind == .class)
                    let packageSymbol = try #require(sema.symbols.lookup(fqName: Array(fqName.dropLast())))
                    #expect(sema.symbols.parentSymbol(for: owner) == packageSymbol)
                    let nominal = try #require(sema.symbols.propertyType(for: owner))
                    #expect(sema.types.kind(of: nominal) == .classType(ClassType(
                        classSymbol: owner, args: [], nullability: .nonNull
                    )))
                }
                for member in ["readLines", "iterator"] {
                    let fqName = ["java", "io", "BufferedReader", member].map(ctx.interner.intern)
                    #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
                }
            } else {
                #expect(directCalls.filter { pathByLink[$0.key] != nil } == baseCalls)
                for link in conveniencePathByLink.keys {
                    #expect(directCalls[link] == false)
                }
            }

            try LoweringPhase().run(ctx)
            let lowered = try #require(ctx.kir)
            let protectedNewLine = lowered.arena.declarations.flatMap { declaration -> [KIRInstruction] in
                guard case let .function(function) = declaration, ctx.interner.resolve(function.name) == "line"
                else { return [] }
                return function.body.filter {
                    guard case let .call(_, name, _, _, canThrow, thrown, _, _) = $0 else { return false }
                    return ctx.interner.resolve(name) == "__kk_buffered_writer_new_line" && canThrow && thrown != nil
                }
            }
            #expect(protectedNewLine.count == 1)

            if !sources.isEmpty {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let found = Set(decoded.compactMap(\.externalLinkName)).intersection(allPathByLink.keys)
                let expected = allPathByLink.filter { pair in sources.contains { $0.path == pair.value } }.keys
                #expect(found == Set(expected))
            }
        }
    }
}

@Suite
struct ReaderSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func readerRangeDispatchAndFullBufferOverloadKeepABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/Reader.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first { $0.path == sourcePath })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasmSources.contains { $0.path == sourcePath })
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "reader-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.Reader
            class CustomReader : Reader() {
                override fun read(buffer: CharArray, offset: Int, length: Int): Int = -1
                override fun close() {}
            }
            fun range(reader: Reader, buffer: CharArray): Int = reader.read(buffer, 0, 1)
            fun full(reader: Reader, buffer: CharArray): Int = reader.read(buffer)
            fun inherited(reader: CustomReader, buffer: CharArray): Int = reader.read(buffer)
            """.utf8))
            if bundled {
                _ = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "ReaderSourceOwnership", inputs: [path], outputPath: "unused.kir", emit: .kirDump,
                target: target, includeStdlib: false, allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ownerFQName = ["java", "io", "Reader"].map(ctx.interner.intern)
            let owners = sema.symbols.lookupAll(fqName: ownerFQName)
            #expect(owners.count == 1)
            let owner = try #require(owners.first)
            let overloads = sema.symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern("read")])
            #expect(overloads.count == 2)
            let range = try #require(overloads.first { sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 3 })
            let full = try #require(overloads.first { sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1 })
            for member in [range, full] {
                #expect(sema.symbols.symbol(member)?.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
            }
            #expect(sema.symbols.externalLinkName(for: range) == "__kk_reader_read_range")
            #expect(sema.symbols.externalLinkName(for: full) == "__kk_reader_read")
            #expect(sema.symbols.symbol(range)?.flags.contains(.abstractType) == true)
            #expect(sema.symbols.symbol(full)?.flags.contains(.abstractType) == false)
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            #expect(layout.vtableSlots[range] == 0)
            #expect(layout.vtableSlots[full] == 1)
            let custom = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("CustomReader")]))
            let customRead = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("CustomReader"), ctx.interner.intern("read")]))
            #expect(sema.symbols.nominalLayout(for: custom)?.vtableSlots[customRead] == 0)
            let kir = try #require(ctx.kir)
            var calls: [String: String] = [:]
            for declaration in kir.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    let caller = ctx.interner.resolve(function.name)
                    if case let .virtualCall(symbol, name, _, arguments, _, _, _, _) = instruction,
                       caller == "inherited", ctx.interner.resolve(name) == "__kk_reader_read" {
                        #expect(symbol == full)
                        #expect(arguments.count == 1)
                        calls[caller] = "__kk_reader_read"
                    }
                    if case let .call(_, name, arguments, _, _, _, _, _) = instruction {
                        let link = ctx.interner.resolve(name)
                        guard link == "__kk_reader_read_range" || link == "__kk_reader_read" else { continue }
                        #expect(arguments.count == (link == "__kk_reader_read_range" ? 4 : 2))
                        calls[caller] = link
                    }
                }
            }
            #expect(calls["range"] == "__kk_reader_read_range")
            #expect(calls["full"] == "__kk_reader_read")
            #expect(calls["inherited"] == "__kk_reader_read")
        }
    }
}

@Suite
struct LinkedStreamPlaceholderReuseTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceClaimsExactOverloadWithoutMovingABIPlaceholders(profile: StdlibProfile) throws {
        let listDeclaration = """
        @kotlin.internal.KsSymbolName("__kk_input_stream_read_bytes")
        public open external fun read(buffer: kotlin.collections.List<out kotlin.Int>): kotlin.Int
        """
        let byteDeclaration = """
        @kotlin.internal.KsSymbolName("__kk_input_stream_read_bytes")
        public open external fun read(buffer: kotlin.ByteArray): kotlin.Int
        """
        let userPath = "read-overloads.kt", sourcePath = "__bundled_native/InputStream.kt"
        var baselineWire: String?
        for declarations in [[], [byteDeclaration], [listDeclaration], [byteDeclaration, listDeclaration], [listDeclaration, byteDeclaration]] {
            let manager = SourceManager()
            _ = manager.addFile(path: userPath, contents: Data("""
            import java.io.InputStream
            fun throughBase(input: InputStream, list: List<Int>, array: ByteArray): Int = input.read(list) + input.read(array)
            """.utf8))
            if !declarations.isEmpty {
                let source = "package java.io\npublic abstract class InputStream protected constructor() : Closeable {\n" + declarations.joined(separator: "\n") + "\n}"
                _ = manager.addFile(path: sourcePath, contents: Data(source.utf8), origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(moduleName: "LinkedStreamPlaceholderReuse", inputs: [userPath],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(), includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(declarations): \(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.InputStream") })
            let sema = try #require(ctx.sema), symbols = sema.symbols
            let fq = ["java", "io", "InputStream"].map(ctx.interner.intern)
            let owner = try #require(symbols.lookupNominal(fqName: fq)), layout = try #require(symbols.nominalLayout(for: owner))
            let reads = symbols.lookupAll(fqName: fq + [ctx.interner.intern("read")]).filter { symbols.functionSignature(for: $0)?.parameterTypes.count == 1 }
            #expect(reads.count == 2)
            let list = try #require(reads.first { id in
                guard let signature = symbols.functionSignature(for: id), case let .classType(type) = sema.types.kind(of: signature.parameterTypes[0]) else { return false }
                return type.args == [.out(sema.types.intType)]
            })
            let bytes = try #require(reads.first { $0 != list })
            for (symbol, declaration, slot) in [(list, listDeclaration, 4), (bytes, byteDeclaration, 5)] {
                #expect(layout.vtableSlots[symbol] == slot)
                #expect(symbols.externalLinkName(for: symbol) == "__kk_input_stream_read_bytes")
                #expect(symbols.symbol(symbol)?.declSite.map { manager.path(of: $0.start.file) } == (declarations.contains(declaration) ? sourcePath : nil))
            }
            let wire = MetadataEncoder().serializeVTableSlots(layout.vtableSlots, symbols: symbols, interner: ctx.interner, mangler: NameMangler(), types: sema.types)
            if let baselineWire { #expect(wire == baselineWire) } else { baselineWire = wire }
            let kir = try #require(ctx.kir)
            let function = try #require(kir.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "throughBase" else { return nil }
                return function
            }.first)
            let slots = function.body.compactMap { instruction -> Int? in
                guard case let .virtualCall(_, _, _, _, _, _, _, .vtable(slot)) = instruction else { return nil }
                return slot
            }
            #expect(slots == [4, 5])
            if declarations == [byteDeclaration] {
                // A different declaration site cannot borrow the authored
                // ByteArray source's shape authority by copying its semantic key.
                let byteSignature = try #require(symbols.functionSignature(for: bytes))
                let sourceRange = try #require(symbols.symbol(bytes)?.declSite)
                let otherSite = SourceRange(start: sourceRange.start, end: SourceLocation(file: sourceRange.end.file, offset: sourceRange.end.offset - 1))
                let other = symbols.define(kind: .function, name: ctx.interner.intern("read"), fqName: fq + [ctx.interner.intern("read")],
                    declSite: otherSite, visibility: .public, flags: [.openType])
                symbols.setParentSymbol(owner, for: other)
                symbols.setFunctionSignature(byteSignature, for: other)
                symbols.setExternalLinkName("__kk_input_stream_read_bytes", for: other)
                let diagnostics = DiagnosticEngine()
                BundledDeclarationIndex.build(ast: try #require(ctx.ast), sourceManager: manager, interner: ctx.interner)
                    .warnSyntheticOverlaps(symbols: symbols, types: sema.types, diagnostics: diagnostics, interner: ctx.interner, sourceManager: manager)
                #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("java.io.InputStream") })
            }
        }
    }

    @Test
    func unresolvedAuthoredLinkedTypeCannotClaimAnUnrelatedPlaceholder() throws {
        let manager = SourceManager(), userPath = "empty.kt", sourcePath = "__bundled_native/InputStream.kt"
        _ = manager.addFile(path: userPath, contents: Data("fun empty() {}".utf8))
        _ = manager.addFile(path: sourcePath, contents: Data("""
            package java.io
            public abstract class InputStream protected constructor() : Closeable {
                @kotlin.internal.KsSymbolName("__kk_input_stream_read_bytes")
                public open external fun read(buffer: kotlin.MissingStreamType): kotlin.Int
            }
            """.utf8), origin: .bundledStdlib)
        let ctx = CompilationContext(options: CompilerOptions(moduleName: "UnresolvedLinkedStream", inputs: [userPath],
            outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
        try runToKIR(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("MissingStreamType") })
        let sema = try #require(ctx.sema), symbols = sema.symbols
        let reads = symbols.lookupAll(fqName: ["java", "io", "InputStream", "read"].map(ctx.interner.intern)).filter {
            symbols.functionSignature(for: $0)?.parameterTypes.count == 1
        }
        let placeholders = reads.filter { symbols.symbol($0)?.declSite == nil }
        #expect(placeholders.count == 2)
        #expect(placeholders.contains { id in
            guard let signature = symbols.functionSignature(for: id), case let .classType(type) = sema.types.kind(of: signature.parameterTypes[0]) else { return false }
            return type.args == [.out(sema.types.intType)]
        })
        #expect(placeholders.contains { id in
            guard let signature = symbols.functionSignature(for: id), case let .classType(type) = sema.types.kind(of: signature.parameterTypes[0]) else { return false }
            return symbols.symbol(type.classSymbol)?.fqName == ["kotlin", "ByteArray"].map(ctx.interner.intern)
        })
    }
}
