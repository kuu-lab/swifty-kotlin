@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropCValuesAliasOwnershipTests {
    enum Mode: String, CaseIterable, Sendable {
        case bare, canonicalSource, aliasedSource, partialSource, canonicalArtifact, aliasedArtifact, partialArtifact, legacyArtifact

        var importsArtifact: Bool {
            self == .canonicalArtifact || self == .aliasedArtifact || self == .partialArtifact || self == .legacyArtifact
        }
        var authored: Bool { self != .bare && self != .legacyArtifact }
        var aliased: Bool { self == .aliasedSource || self == .aliasedArtifact || partial }
        var partial: Bool { self == .partialSource || self == .partialArtifact }
    }

    private func addFixtures(to ctx: CompilationContext, mode: Mode) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotations = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        guard mode.authored else { return }
        let authored = try #require(sources.first { $0.path.hasSuffix("/cinterop/ArrayCValues.kt") })
        var text = try #require(String(data: authored.contents, encoding: .utf8))
        if mode.aliased {
            let substitutions = [
                ("kotlinx.cinterop.CValues<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>", "CValues<ByteVar>"),
                ("kotlin.UIntArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.UIntVar>", "NativeUIntInput.toCValues(): NativeUIntOutput"),
                ("kotlinx.cinterop.CValues<kotlinx.cinterop.ULongVar>", "CValues<NativeULongVar>"),
                ("kotlinx.cinterop.CValues<kotlinx.cinterop.UByteVar>", "CValues<NativeUByteVar>"),
            ]
            for (old, new) in substitutions {
                try #require(text.components(separatedBy: old).count == 2)
                text = text.replacingOccurrences(of: old, with: new)
            }
            text += """

                public typealias NativeUIntInput = kotlin.UIntArray
                public typealias NativeUIntOutput = CValues<UIntVar>
                public typealias NativeULongVar = ULongVar
                public typealias NativeUByteVar = UByteVar

                """
        }
        if mode.partial {
            let removed = """
                @kotlin.internal.KsSymbolName("kk_uByteArray_toCValues")
                public external fun kotlin.UByteArray.toCValues(): CValues<NativeUByteVar>
                """
            try #require(text.components(separatedBy: removed).count == 2)
            text = text.replacingOccurrences(of: removed, with: "")
        }
        _ = ctx.sourceManager.addFile(path: authored.path, contents: Data(text.utf8), origin: .bundledStdlib)
    }

    @Test(arguments: Mode.allCases)
    func equivalentAliasSpellingsOwnExactArrayConversion(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ArrayCValues.kklib")
        var exportedLinks: Set<String> = []
        if mode.importsArtifact {
            let producer = makeCompilationContext(inputs: [], moduleName: "ArrayCValues", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addFixtures(to: producer, mode: mode)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            let producerSema = try #require(producer.sema)
            let producerName = ["kotlinx", "cinterop", "toCValues"].map(producer.interner.intern)
            for link in ["kk_byteArray_toCValues", "kk_uIntArray_toCValues", "kk_uLongArray_toCValues", "kk_uByteArray_toCValues"] {
                let linked = producerSema.symbols.lookupAll(fqName: producerName).filter {
                    producerSema.symbols.externalLinkName(for: $0) == link
                }
                let declaration = try #require(linked.count == 1 ? linked.first : nil)
                let isBootstrap = !mode.authored || (mode.partial && link == "kk_uByteArray_toCValues")
                #expect(producerSema.symbols.isSyntheticStubSymbol(declaration) == isBootstrap,
                        "Actual producer ownership for \(mode) \(link)")
            }
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(
                with: Data(contentsOf: library.appendingPathComponent("manifest.json"))
            ) as? [String: Any])
            let metadataPath = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadataPath)))
            let arrayRecords = records.filter { $0.fqName == "kotlinx.cinterop.toCValues" }
            let linkedRecords = arrayRecords.compactMap(\.externalLinkName)
            #expect(linkedRecords.count == Set(linkedRecords).count)
            exportedLinks = Set(linkedRecords)
            let authoredLinks: Set<String> = !mode.authored ? [] : mode.partial
                ? ["kk_byteArray_toCValues", "kk_uIntArray_toCValues", "kk_uLongArray_toCValues"]
                : ["kk_byteArray_toCValues", "kk_uIntArray_toCValues", "kk_uLongArray_toCValues", "kk_uByteArray_toCValues"]
            #expect(authoredLinks.isSubset(of: exportedLinks))
        }
        let path = "/virtual/array-cvalues-alias.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: mode.importsArtifact ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlin.ExperimentalUnsignedTypes::class)
            import kotlinx.cinterop.*
            import kotlinx.cinterop.toCValues as copiedCValues
            fun bytes(values: ByteArray): CValues<ByteVar> = values.copiedCValues()
            fun uints(values: UIntArray): CValues<UIntVar> = values.copiedCValues()
            fun ulongs(values: ULongArray): CValues<ULongVar> = values.copiedCValues()
            fun ubytes(values: UByteArray): CValues<UByteVar> = values.copiedCValues()
            fun directUInts(values: UIntArray): CValues<UIntVar> = values.toCValues()
            """.utf8))
        if !mode.importsArtifact { try addFixtures(to: ctx, mode: mode) }
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let fqName = package + [ctx.interner.intern("toCValues")]
        let cValues = try #require(ctx.symbol("kotlinx.cinterop.CValues"))
        let byteVar = try #require(ctx.symbol("kotlinx.cinterop.ByteVarOf"))
        let rows = [
            ("bytes", "ByteArray", "ByteVarOf", "kk_byteArray_toCValues"),
            ("uints", "UIntArray", "UIntVar", "kk_uIntArray_toCValues"),
            ("ulongs", "ULongArray", "ULongVar", "kk_uLongArray_toCValues"),
            ("ubytes", "UByteArray", "UByteVar", "kk_uByteArray_toCValues"),
        ]
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("'toCValues'") })
        for (name, array, element, link) in rows {
            let all = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.externalLinkName(for: $0) == link }
            #expect(all.count == 1, "\(mode) \(array) linked declaration count")
            let arraySymbol = try #require(ctx.symbol("kotlin.\(array)"))
            let receiverType = sema.types.make(.classType(ClassType(classSymbol: arraySymbol, args: [], nullability: .nonNull)))
            let elementSymbol = element == "ByteVarOf" ? byteVar : try #require(ctx.symbol("kotlinx.cinterop.\(element)"))
            let elementArgs: [TypeArg] = element == "ByteVarOf" ? [.invariant(sema.types.byteType)] : []
            let elementType = sema.types.make(.classType(ClassType(classSymbol: elementSymbol, args: elementArgs, nullability: .nonNull)))
            let resultType = sema.types.make(.classType(ClassType(classSymbol: cValues, args: [.invariant(elementType)], nullability: .nonNull)))
            let ordinaryExpected = mode.authored && !(mode.partial && name == "ubytes")
            let declaration = try #require(all.first { candidate in
                if mode.importsArtifact {
                    // The actual producer above proves whether this record
                    // came from authored declarations or the bare bootstrap.
                    // Imported linked stubs carry valid metadata, not a
                    // consumer-local synthetic stub marker.
                    return exportedLinks.contains(link)
                        ? sema.symbols.isImportedStdlibSymbol(candidate)
                        : sema.symbols.isSyntheticStubSymbol(candidate)
                }
                if ordinaryExpected {
                    return sema.symbols.isSourceBackedSymbol(candidate) && !sema.symbols.isSyntheticStubSymbol(candidate)
                }
                return sema.symbols.isSyntheticStubSymbol(candidate)
            })
            let signature = try #require(sema.symbols.functionSignature(for: declaration))
            #expect(signature.receiverType == receiverType)
            #expect(signature.returnType == resultType)
            #expect(signature.parameterTypes.isEmpty)
            #expect(!signature.canThrow)
            for spelling in name == "uints" ? [name, "directUInts"] : [name] {
                let body = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                    guard case let .funDecl(function) = ast.arena.decl(decl),
                          ctx.interner.resolve(function.name) == spelling,
                          case let .expr(expr, _) = function.body else { return nil }
                    return expr
                }.first)
                let chosen = try #require(sema.bindings.callBinding(for: body)?.chosenCallee)
                // A source-only exact synthetic member alias may still carry
                // the same linked function. Explicit aliases must be lexical.
                let memberAlias = spelling == "directUInts" && mode.authored && !mode.importsArtifact
                    && sema.symbols.symbol(chosen)?.flags.contains(.extensionMemberAlias) == true
                    && sema.symbols.externalLinkName(for: chosen) == link
                    && sema.symbols.functionSignature(for: chosen) == signature
                #expect(chosen == declaration || memberAlias, "\(mode) \(spelling): exact lexical ownership")
            }
        }
    }
}
