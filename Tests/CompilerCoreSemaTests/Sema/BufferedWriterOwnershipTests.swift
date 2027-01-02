@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BufferedWriterDispatchSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceOverridesKeepWriterSlotsAndExceptionABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_java/io/BufferedWriter.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasmSource = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
            .first { $0.path == sourcePath }
        let linkage: [String: (method: String, arity: Int, slot: Int)] = [
            "__kk_buffered_writer_write": ("write", 1, 0),
            "__kk_buffered_writer_flush": ("flush", 0, 1),
            "__kk_buffered_writer_close_throwing": ("close", 0, 2),
            "__kk_buffered_writer_write_range": ("write", 3, 3),
        ]
        for (target, library) in [
            (TargetTriple.hostDefault(), nil), (.hostDefault(), source),
            (.wasmWASI, nil), (.wasmWASI, wasmSource),
        ] {
            let path = "buffered-writer-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.BufferedWriter
            import java.io.Writer

            fun throughBase(writer: Writer, chars: CharArray) {
                writer.write("a")
                writer.write(chars, 0, 1)
                writer.flush()
                writer.close()
            }

            fun throughConcrete(writer: BufferedWriter, chars: CharArray) {
                writer.write(text = "a")
                writer.write(buffer = chars, offset = 0, length = 1)
                writer.flush()
                writer.close()
            }
            """.utf8))
            if let library {
                _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "BufferedWriterDispatchSourceOwnership", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            for (functionName, owner) in [("throughBase", "Writer"), ("throughConcrete", "BufferedWriter")] {
                let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
                    guard case let .function(function) = entry, ctx.interner.resolve(function.name) == functionName
                    else { return nil }
                    return function
                }.first)
                var seen: Set<String> = []
                for instruction in function.body {
                    let symbol: SymbolID?
                    let arguments: [KIRExprID]
                    let dispatch: KIRDispatchKind?
                    let canThrow: Bool
                    switch (owner, instruction) {
                    case let ("Writer", .virtualCall(chosen, _, _, args, _, throwing, _, plan)):
                        (symbol, arguments, canThrow, dispatch) = (chosen, args, throwing, plan)
                    case let ("BufferedWriter", .call(chosen, _, args, _, throwing, thrown, _, _)):
                        #expect(thrown != nil)
                        (symbol, arguments, canThrow, dispatch) = (chosen, args, throwing, nil)
                    default:
                        continue
                    }
                    guard let member = symbol.flatMap(sema.symbols.symbol) else { continue }
                    guard let link = sema.symbols.externalLinkName(for: member.id),
                          let expected = linkage[link] else { continue }
                    let inserted = seen.insert(link).inserted
                    #expect(inserted)
                    #expect(member.fqName.map(ctx.interner.resolve) == ["java", "io", owner, expected.method])
                    #expect(dispatch == (owner == "Writer" ? .vtable(slot: expected.slot) : nil))
                    #expect(arguments.count == expected.arity + (owner == "Writer" ? 0 : 1))
                    if expected.slot == 3 {
                        #expect(member.flags.contains(.abstractType) == (owner == "Writer"))
                        #expect(member.flags.contains(.overrideMember) == (owner == "BufferedWriter"))
                    }
                    #expect(canThrow)
                    let sourceOrigin = owner == "BufferedWriter" && library != nil ? sourcePath : nil
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == sourceOrigin)
                }
                #expect(seen == Set(linkage.keys))
            }

            if library != nil {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let found = decoded.filter { $0.fqName.hasPrefix("java.io.BufferedWriter.") }.compactMap(\.externalLinkName)
                #expect(Set(found).isSuperset(of: linkage.keys))
            }
        }
    }
}

@Suite
struct WriterBufferedSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func bundledWriterFactoriesKeepOverloadsAndExceptionABI(profile: StdlibProfile) throws {
        let path = "__bundled_native/WriterBuffering.kt"
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == path
        })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasmSources.contains { $0.path == path })
        let linkage = ["__kk_writer_buffered_default": 1, "__kk_writer_buffered": 2]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let userPath = "writer-buffering-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: userPath, contents: Data("""
            import java.io.BufferedWriter
            import java.io.Writer
            import kotlin.io.buffered

            fun defaults(writer: Writer): BufferedWriter = writer.buffered()
            fun sized(writer: Writer, size: Int): BufferedWriter? =
                try { writer.buffered(bufferSize = size) } catch (failure: Throwable) { null }
            fun throughBase(writer: Writer) {
                writer.write("data")
                writer.flush()
            }
            """.utf8))
            if bundled {
                _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "WriterBufferedSourceOwnership", inputs: [userPath],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let writer = try #require(sema.symbols.lookup(fqName: ["java", "io", "Writer"].map(ctx.interner.intern)))
            let receiverType = try #require(sema.symbols.propertyType(for: writer))
            let bufferedFQName = ["kotlin", "io", "buffered"].map(ctx.interner.intern)
            let writerOverloads = sema.symbols.lookupAll(fqName: bufferedFQName).filter {
                sema.symbols.functionSignature(for: $0)?.receiverType == receiverType
            }
            #expect(writerOverloads.count == linkage.count)
            if !bundled {
                // The bootstrap extension helper only registers non-vararg
                // parameters; independently verify every existing arity and
                // retain its distinct default-argument flags.
                let rows: [(String, String, [Bool])] = [
                    ("InputStream", "copyTo", [false, true]),
                    ("OutputStream", "bufferedWriter", [true]),
                    ("Reader", "readText", []),
                    ("Reader", "copyTo", [false, false]),
                    ("Reader", "copyTo", [false]),
                    ("Writer", "buffered", []),
                    ("Writer", "buffered", [false]),
                ]
                for (owner, name, defaults) in rows {
                    let ownerSymbol = try #require(sema.symbols.lookupNominal(
                        fqName: ["java", "io", owner].map(ctx.interner.intern)
                    ))
                    let ownerType = try #require(sema.symbols.propertyType(for: ownerSymbol))
                    let overloads = sema.symbols.lookupAll(fqName: ["kotlin", "io", name].map(ctx.interner.intern))
                        .compactMap { sema.symbols.functionSignature(for: $0) }
                        .filter { $0.receiverType == ownerType && $0.parameterTypes.count == defaults.count }
                    try #require(overloads.count == 1)
                    let signature = overloads[0]
                    #expect(signature.valueParameterHasDefaultValues == defaults)
                    #expect(signature.valueParameterIsVararg == Array(repeating: false, count: defaults.count))
                }
            }
            let calls = module.arena.declarations.flatMap { declaration -> [KIRInstruction] in
                guard case let .function(function) = declaration else { return [] }
                return function.body
            }
            var seen: Set<String> = []
            var slots: Set<Int> = []
            for call in calls {
                if case let .virtualCall(_, name, _, _, _, canThrow, _, .vtable(slot)) = call,
                   ["__kk_buffered_writer_write", "__kk_buffered_writer_flush"].contains(ctx.interner.resolve(name))
                {
                    #expect(canThrow)
                    slots.insert(slot)
                }
                guard case let .call(symbol, name, arguments, _, _, _, _, _) = call,
                      let arity = linkage[ctx.interner.resolve(name)]
                else { continue }
                seen.insert(ctx.interner.resolve(name))
                #expect(arguments.count == arity)
                let declaration = try #require(symbol.flatMap(sema.symbols.symbol))
                let targetABI = ctx.interner.resolve(name)
                let targetSignature = sema.symbols.functionSignature(for: declaration.id)
                let owner = try #require(writerOverloads.first {
                    sema.symbols.externalLinkName(for: $0) == targetABI
                        && sema.symbols.functionSignature(for: $0) == targetSignature
                })
                let original = try #require(sema.symbols.symbol(owner))
                #expect(original.declSite.map { manager.path(of: $0.start.file) } == (bundled ? path : nil))
                if owner != declaration.id {
                    // Runtime-linked source extensions may be called through
                    // their member alias; require the alias to have the exact
                    // source signature and bridge rather than another stub.
                    #expect(bundled)
                    #expect(declaration.flags.contains(.extensionMemberAlias))
                    #expect(sema.symbols.parentSymbol(for: declaration.id) == writer)
                }
            }
            #expect(seen == Set(linkage.keys))
            #expect(slots == [0, 1])

            try LoweringPhase().run(ctx)
            let lowered = try #require(ctx.kir)
            let sized = try #require(lowered.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "sized"
                else { return nil }
                return function
            }.first)
            let protectedCalls = sized.body.filter {
                guard case let .call(_, name, _, _, canThrow, thrownResult, _, _) = $0 else { return false }
                return ctx.interner.resolve(name) == "__kk_writer_buffered" && canThrow && thrownResult != nil
            }
            #expect(protectedCalls.count == 1)

            if bundled {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let writerRecords = decoded.filter {
                    $0.fqName == "kotlin.io.buffered" && $0.receiverOwnerFQName == "java.io.Writer"
                }
                #expect(writerRecords.count == linkage.count)
                #expect(Set(writerRecords.compactMap(\.externalLinkName)) == Set(linkage.keys))
            }
        }
    }
}
