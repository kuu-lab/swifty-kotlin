@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerWideDecoderAliasOwnershipTests {
    private static let rows = [
        ("signed", "toKString", "ShortVar", "kk_cpointer_toKStringFromUtf16"),
        ("unsigned", "toKString", "UShortVar", "kk_cpointer_toKStringFromUtf16"),
        ("utf16", "toKStringFromUtf16", "UShortVar", "kk_cpointer_toKStringFromUtf16"),
        ("utf32", "toKStringFromUtf32", "IntVar", "kk_cpointer_toKStringFromUtf32"),
    ]
    private static let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.ShortVar
        import kotlinx.cinterop.UShortVar
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.toKString as decode
        import kotlinx.cinterop.toKStringFromUtf16 as decode16
        import kotlinx.cinterop.toKStringFromUtf32 as decode32
        fun signed(p: CPointer<ShortVar>): String = p.decode()
        fun unsigned(p: CPointer<UShortVar>): String = p.decode()
        fun utf16(p: CPointer<UShortVar>): String = p.decode16()
        fun utf32(p: CPointer<IntVar>): String = p.decode32()
        """

    private func addFixture(to ctx: CompilationContext, mode: String) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotations = try #require(sources.first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        guard mode != "absent" else { return }
        let source = try #require(sources.first { $0.path.hasSuffix("/CPointerWideStringConversions.kt") })
        var contents = try #require(String(data: source.contents, encoding: .utf8))
        if mode == "partial" {
            let missing = """
                @kotlin.internal.KsSymbolName("kk_cpointer_toKStringFromUtf32")
                public external fun kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>.toKStringFromUtf32(): kotlin.String
                """
            try #require(contents.contains(missing))
            contents = contents.replacingOccurrences(of: missing, with: "")
        }
        if mode != "exact" {
            contents = contents.replacingOccurrences(of: "package kotlinx.cinterop", with: """
                package kotlinx.cinterop
                import kotlinx.cinterop.CPointer as PointerAlias
                import kotlinx.cinterop.ShortVar as SignedElement
                import kotlinx.cinterop.UShortVar as UnsignedElement
                import kotlinx.cinterop.IntVar as WideElement
                """)
            for (element, alias) in [("ShortVar", "SignedElement"), ("UShortVar", "UnsignedElement"), ("IntVar", "WideElement")] {
                contents = contents.replacingOccurrences(of: "kotlinx.cinterop.CPointer<kotlinx.cinterop.\(element)>", with: "PointerAlias<\(alias)>")
            }
        }
        _ = ctx.sourceManager.addFile(path: source.path, contents: Data(contents.utf8), origin: .bundledStdlib)
    }

    @Test(arguments: ["absent", "exact", "alias", "partial"])
    func sourceWideDecoderUsesExactResolvedOrdinaryOwnership(mode: String) throws {
        let path = "/virtual/wide-decoders.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        try addFixture(to: ctx, mode: mode)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(ctx)
        try verify(ctx, mode: mode, imported: false, usagePresent: true)
    }

    @Test(arguments: ["alias", "partial", "absent"])
    func currentArtifactWideDecoderPreservesActualProducerOwnership(mode: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("WideDecoders.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "WideDecoders", emit: .library, outputPath: library.path,
            includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
        try addFixture(to: producer, mode: mode)
        try runToLowering(producer)
        try verify(producer, mode: mode, imported: false, usagePresent: false)
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with:
            Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
        #expect(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
        for spelling in ["toKString", "toKStringFromUtf16", "toKStringFromUtf32"] {
            let linkedRows = records.filter { record in
                record.kind == .function && record.fqName == "kotlinx.cinterop." + spelling
                    && ["kk_cpointer_toKStringFromUtf16", "kk_cpointer_toKStringFromUtf32"].contains(record.externalLinkName ?? record.mangledName)
            }
            let expectedCount = mode == "absent" || (mode == "partial" && spelling == "toKStringFromUtf32")
                ? 0 : (spelling == "toKString" ? 2 : 1)
            #expect(linkedRows.count == expectedCount, "\(mode), \(spelling)")
        }
        let path = "/virtual/wide-decoder-consumer.kt"
        let consumer = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: library.path,
            allowDefaultStdlibLibrary: false)
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(consumer)
        try verify(consumer, mode: mode, imported: true, usagePresent: true)
    }

    @Test
    func samePackageUserWideDecoderRemainsAnOrdinaryUnlinkedDeclaration() throws {
        let path = "/virtual/UserWideDecoder.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        let file = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop
            fun CPointer<ShortVar>.toKString(): String = "custom"
            fun call(p: CPointer<ShortVar>): String = p.toKString()
            """.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.code))")
        let sema = try #require(ctx.sema)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let element = try #require(ctx.symbol("kotlinx.cinterop.ShortVar"))
        let elementType = sema.types.make(.classType(ClassType(classSymbol: element, args: [], nullability: .nonNull)))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: pointer, args: [.invariant(elementType)], nullability: .nonNull)))
        let matches = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "toKString"].map(ctx.interner.intern)).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == receiver
        }
        try #require(matches.count == 2)
        let authored = try #require(matches.first { sema.symbols.symbol($0)?.declSite?.start.file == file })
        #expect(!sema.symbols.isSyntheticStubSymbol(authored))
        #expect(sema.symbols.externalLinkName(for: authored) == nil)
        let runtime = try #require(matches.first { sema.symbols.externalLinkName(for: $0) == "kk_cpointer_toKStringFromUtf16" })
        #expect(runtime != authored)
        #expect(sema.symbols.isSyntheticStubSymbol(runtime))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == authored })
    }

    private func verify(_ ctx: CompilationContext, mode: String, imported: Bool, usagePresent: Bool) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("toKString") })
        let sema = try #require(ctx.sema)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        for (function, spelling, elementName, link) in Self.rows {
            let element = try #require(ctx.symbol("kotlinx.cinterop.\(elementName)"))
            let elementType = sema.types.make(.classType(ClassType(classSymbol: element, args: [], nullability: .nonNull)))
            let receiverType = sema.types.make(.classType(ClassType(classSymbol: pointer, args: [.invariant(elementType)], nullability: .nonNull)))
            let allCandidates = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", spelling].map(ctx.interner.intern))
            let candidates = allCandidates.filter { symbol in
                guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                return signature.receiverType == receiverType && signature.parameterTypes.isEmpty && signature.returnType == sema.types.stringType
            }
            try #require(candidates.count == 1, "\(mode), \(imported), \(function), \(candidates)")
            let callee = try #require(candidates.first)
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            #expect(sema.symbols.externalLinkName(for: callee) == link)
            #expect(!signature.canThrow)
            let authored = mode != "absent" && !(mode == "partial" && function == "utf32")
            if !imported {
                #expect(sema.symbols.isSourceBackedSymbol(callee) == authored, "\(mode), \(function)")
                #expect(sema.symbols.symbol(callee)?.flags.contains(.synthetic) == !authored, "\(mode), \(function)")
            } else {
                let importedOwner = sema.symbols.isImportedStdlibSymbol(callee)
                #expect(importedOwner == authored, "\(mode), \(function)")
            }
            if usagePresent {
                let module = try #require(ctx.kir)
                let user = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == function })
                let hasExpectedCall = user.body.contains { instruction in
                    guard case let .call(symbol, calleeName, arguments, _, canThrow, _, _, _) = instruction else { return false }
                    return symbol == callee && ctx.interner.resolve(calleeName) == link && arguments.count == 1 && !canThrow
                }
                #expect(hasExpectedCall, "\(mode), \(function)")
            }
        }
    }
}
