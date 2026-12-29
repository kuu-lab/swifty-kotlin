@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerSetterFallbackProvenanceTests {
    private func addSetterFixtures(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotations = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        let file = try #require(sources.first { $0.path.hasSuffix("/cinterop/CPointerPrimitiveSetters.kt") })
        var text = try #require(String(data: file.contents, encoding: .utf8))
        for index in ["Int", "Long"] {
            let absent = """
                @kotlin.internal.KsSymbolName("kk_cpointer_set_uint")
                public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>.set(index: kotlin.\(index), value: kotlin.UInt): kotlin.Unit
                """
            try #require(text.components(separatedBy: absent).count == 2)
            text = text.replacingOccurrences(of: absent, with: "")
        }
        _ = ctx.sourceManager.addFile(path: file.path, contents: Data(text.utf8), origin: .bundledStdlib)
    }

    private func exactMissingUIntSetterRows(in ctx: CompilationContext) throws -> [String: SymbolID] {
        let sema = try #require(ctx.sema)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let element = try #require(ctx.symbol("kotlinx.cinterop.UIntVar"))
        let pointee = sema.types.make(.classType(ClassType(classSymbol: element, args: [], nullability: .nonNull)))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: pointer, args: [.invariant(pointee)], nullability: .nonNull)))
        let fqName = ["kotlinx", "cinterop", "set"].map(ctx.interner.intern)
        var result: [String: SymbolID] = [:]
        for width in ["Int", "Long"] {
            let indexType = width == "Int" ? sema.types.intType : sema.types.longType
            let matches = sema.symbols.lookupAll(fqName: fqName).filter { id in
                guard sema.symbols.externalLinkName(for: id) == "kk_cpointer_set_uint",
                    let signature = sema.symbols.functionSignature(for: id) else { return false }
                return signature.receiverType == receiver && signature.parameterTypes == [indexType, sema.types.uintType]
                    && signature.returnType == sema.types.unitType
            }
            #expect(matches.count == 1)
            let fallback = try #require(matches.first)
            #expect(sema.symbols.isSyntheticStubSymbol(fallback))
            #expect(!sema.symbols.isImportedStdlibSymbol(fallback))
            #expect(sema.symbols.symbol(fallback)?.flags.contains(.postHeaderLinkedConcreteOperatorFallback) == true)
            result[width] = fallback
        }
        return result
    }

    @Test(arguments: [false, true])
    func missingBothUIntSetterWidths(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("MissingPointerOperators.kklib")
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "MissingPointerOperators", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addSetterFixtures(to: producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            _ = try exactMissingUIntSetterRows(in: producer)
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(with:
                Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
            let metadata = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
            #expect(!records.contains { $0.fqName == "kotlinx.cinterop.set" && ($0.externalLinkName ?? $0.mangledName) == "kk_cpointer_set_uint" })
            #expect(records.contains { $0.fqName == "kotlinx.cinterop.set" && ($0.externalLinkName ?? $0.mangledName) == "kk_cpointer_set_int" })
        }
        let path = "/virtual/missing-uint-set-widths.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            import kotlinx.cinterop.set as write
            fun missingUIntDirectInt(p: CPointer<UIntVar>, i: Int, value: UInt): Unit = p.set(index = i, value = value)
            fun missingUIntAliasInt(p: CPointer<UIntVar>, i: Int, value: UInt): Unit = p.write(index = i, value = value)
            fun missingUIntOperatorInt(p: CPointer<UIntVar>, i: Int, value: UInt) { p[i] = value }
            fun missingUIntDirectLong(p: CPointer<UIntVar>, i: Long, value: UInt): Unit = p.set(index = i, value = value)
            fun missingUIntAliasLong(p: CPointer<UIntVar>, i: Long, value: UInt): Unit = p.write(index = i, value = value)
            fun missingUIntOperatorLong(p: CPointer<UIntVar>, i: Long, value: UInt) { p[i] = value }
            """.utf8))
        if !imported { try addSetterFixtures(to: ctx) }
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer") && $0.message.contains("'set'")
        })
        let candidates = try exactMissingUIntSetterRows(in: ctx)
        let ordinaryPeers = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "set"].map(ctx.interner.intern))
            .filter { sema.symbols.isSourceBackedSymbol($0) && !sema.symbols.isSyntheticStubSymbol($0) }
        #expect(!ordinaryPeers.isEmpty)
        #expect(ordinaryPeers.allSatisfy { sema.symbols.symbol($0)?.flags.contains(.postHeaderLinkedConcreteOperatorFallback) == false })
        let file = try #require(ast.sortedFiles.first { ctx.sourceManager.path(of: $0.fileID) == path })
        let scopes = TypeCheckScopeBuilder().buildFileScopes(ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager)
        let scope = try #require(scopes[file.fileID.rawValue])
        for width in ["Int", "Long"] {
            let fallback = try #require(candidates[width])
            #expect(scope.lookupMergingChain(ctx.interner.intern("set")).contains(fallback))
            #expect(scope.lookupMergingChain(ctx.interner.intern("write")).contains(fallback))
            for name in ["missingUIntDirect" + width, "missingUIntAlias" + width, "missingUIntOperator" + width] {
                let function = try #require(findAllKIRFunctions(in: module).first(where: { ctx.interner.resolve($0.name) == name }))
                let calls = function.body.compactMap { instruction -> SymbolID? in
                    guard case let .call(symbol?, callee, arguments, _, canThrow, _, _, _) = instruction,
                        ctx.interner.resolve(callee) == "kk_cpointer_set_uint", arguments.count == 3, !canThrow else { return nil }
                    return symbol
                }
                #expect(calls == [fallback], "\(imported) \(name)")
            }
            // Prove this is registration authority rather than a broad
            // wildcard change: the otherwise identical unproven symbol
            // cannot claim the exception with no same-link source peer.
            sema.symbols.removeFlags(.postHeaderLinkedConcreteOperatorFallback, for: fallback)
            #expect(!hasOnlyDistinctLinkedConcreteOperatorOverloads(fallback, symbols: sema.symbols,
                types: sema.types, sourceManager: ctx.sourceManager))
            sema.symbols.insertFlags(.postHeaderLinkedConcreteOperatorFallback, for: fallback)
        }
    }

    @Test(arguments: [false, true])
    func ordinaryProjectOperatorCannotAcquirePostHeaderProvenance(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ProjectPointerOperator.kklib")
        let userPath = "/virtual/project-pointer-operator.kt"
        let userSource = """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop
            public operator fun CPointer<UIntVar>.set(index: Int, value: UInt): Unit { }
            """
        var producerLink: String?
        if imported {
            let producer = makeCompilationContext(inputs: [userPath], moduleName: "ProjectPointerOperator", emit: .library,
                outputPath: library.path, includeStdlib: false)
            _ = producer.sourceManager.addFile(path: userPath, contents: Data(userSource.utf8))
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(with:
                Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
            let metadata = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
            let authored = records.filter { $0.fqName == "kotlinx.cinterop.set" }
            try #require(authored.count == 1)
            let user = try #require(authored.first)
            producerLink = user.externalLinkName ?? user.mangledName
            #expect(producerLink != "kk_cpointer_set_uint")
        }
        let path = imported ? "/virtual/project-operator-consumer.kt" : userPath
        let ctx = makeCompilationContext(inputs: [path], searchPaths: imported ? [library.path] : [], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data((imported ? "fun marker(): Int = 1" : userSource).utf8))
        try addSetterFixtures(to: ctx)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let matches = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "set"].map(ctx.interner.intern))
        let ordinary = try #require(matches.first { id in
            guard let symbol = sema.symbols.symbol(id) else { return false }
            if imported { return symbol.flags.contains(.importedLibrary) && !sema.symbols.isImportedStdlibSymbol(id) }
            return symbol.declSite.map { ctx.sourceManager.path(of: $0.start.file) == userPath } == true
        })
        #expect(sema.symbols.isSourceBackedSymbol(ordinary))
        #expect(sema.symbols.symbol(ordinary)?.flags.contains(.postHeaderLinkedConcreteOperatorFallback) == false)
        #expect(sema.symbols.externalLinkName(for: ordinary) == producerLink)
        let fallback = try #require(try exactMissingUIntSetterRows(in: ctx)["Int"])
        #expect(fallback != ordinary)
        #expect(!hasOnlyDistinctLinkedConcreteOperatorOverloads(fallback, symbols: sema.symbols,
            types: sema.types, sourceManager: ctx.sourceManager))
    }

    @Test
    func markedTrueTwinAndBareFallbackRemainIneligible() throws {
        let path = "/virtual/marked-setter-twin.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("fun marker(): Int = 1".utf8))
        try addSetterFixtures(to: ctx)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        #expect(!ctx.diagnostics.hasError)
        let name = ["kotlinx", "cinterop", "set"].map(ctx.interner.intern)
        let source = try #require(sema.symbols.lookupAll(fqName: name).first { id in
            sema.symbols.isSourceBackedSymbol(id) && !sema.symbols.isSyntheticStubSymbol(id)
                && sema.symbols.externalLinkName(for: id) == "kk_cpointer_set_int"
                && sema.symbols.functionSignature(for: id)?.parameterTypes.first == sema.types.intType
        })
        let signature = try #require(sema.symbols.functionSignature(for: source))
        let twin = sema.symbols.define(kind: .function, name: try #require(name.last), fqName: name,
            declSite: nil, visibility: .public, flags: [.synthetic, .operatorFunction, .postHeaderLinkedConcreteOperatorFallback])
        try #require(twin != source)
        sema.symbols.setFunctionSignature(signature, for: twin)
        sema.symbols.setExternalLinkName("kk_cpointer_set_int", for: twin)
        #expect(!hasOnlyDistinctLinkedConcreteOperatorOverloads(twin, symbols: sema.symbols,
            types: sema.types, sourceManager: ctx.sourceManager))
        let diagnostics = DiagnosticEngine()
        sema.bundledIndex.warnSyntheticOverlaps(symbols: sema.symbols, types: sema.types,
            diagnostics: diagnostics, interner: ctx.interner, sourceManager: ctx.sourceManager)
        #expect(diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer") && $0.message.contains("'set'")
        })
        let bare = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = bare.sourceManager.addFile(path: path, contents: Data("fun marker(): Int = 1".utf8))
        try runSema(bare)
        let bareSema = try #require(bare.sema)
        #expect(!bare.diagnostics.hasError)
        let missing = try exactMissingUIntSetterRows(in: bare)
        for fallback in missing.values {
            #expect(!hasOnlyDistinctLinkedConcreteOperatorOverloads(fallback, symbols: bareSema.symbols,
                types: bareSema.types, sourceManager: bare.sourceManager))
        }
    }
}
