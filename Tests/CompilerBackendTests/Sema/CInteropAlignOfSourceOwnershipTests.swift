@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CInteropAlignOfSourceOwnershipTests {
    private func addFixture(to ctx: CompilationContext, sourceOwned: Bool) throws {
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let suffixes = ["/internal/Annotations.kt"]
            + (sourceOwned ? ["/cinterop/CVariableAlignment.kt", "/cinterop/CVariableSize.kt"] : [])
        for suffix in suffixes {
            let file = try #require(bundled.first { $0.path.hasSuffix(suffix) }, "\(suffix)")
            _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        }
    }

    private let program = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun narrow(): Int = alignOf<ByteVar>()
        fun medium(): Int = alignOf<ShortVar>()
        fun word(): Int = alignOf<IntVar>()
        fun wide(): Int = alignOf<LongVar>()
        fun aggregate(): Int = alignOf<CStructVar>()
        fun enumeration(): Int = alignOf<CEnumVar>()
        public inline fun <reified T : CVariable> forwarded(): Int = alignOf<T>()
        fun explicitWidening(): Long = alignOf<IntVar>().toLong()
        fun sizeUnchanged(): Long = sizeOf<IntVar>()
        fun choose(value: Int): Int = 1
        fun choose(value: Long): Long = 2L
        fun inferred() = choose(alignOf<IntVar>())
        """

    @Test(arguments: ["bare", "source", "artifact", "legacyArtifact"])
    func alignOfUsesOfficialIntAndOneRealReifiedOperand(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Layout.kklib")
        let authored = mode == "source" || mode == "artifact"
        let imported = mode == "artifact" || mode == "legacyArtifact"
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "Layout", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addFixture(to: producer, sourceOwned: authored)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent("metadata.bin")))
            let rows = records.filter { $0.fqName == "kotlinx.cinterop.alignOf" && $0.kind == .function }
            if authored {
                let row = try #require(rows.first)
                #expect(rows.count == 1)
                #expect(row.visibility == .public)
                #expect(row.reifiedTypeParameterIndices == [0])
                #expect(row.arity == 0)
                // Inline metadata promises an emitted inline KIR body, not
                // the source modifier on a bodyless linked declaration.
                #expect(!row.isInline)
                #expect(row.callableBodyOrigin == .noSourceBody)
                #expect(row.typeSignature == "F0<I>")
                #expect(row.typeParameterUpperBoundsSignatures == [["Lkotlinx.cinterop.CVariable;"]])
                #expect(row.externalLinkName == "kk_cinterop_alignof")
            } else {
                // Omission-based compatibility, not a fabricated old descriptor.
                #expect(rows.isEmpty)
            }
        }
        let path = "/virtual/align-of-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(program.utf8))
        if !imported { try addFixture(to: ctx, sourceOwned: authored) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let variable = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("CVariable")]))
        let bound = sema.types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
        for (name, link, result) in [("alignOf", "kk_cinterop_alignof", sema.types.intType),
            ("sizeOf", "kk_cinterop_sizeof", sema.types.longType)] {
            let ids = sema.symbols.lookupAll(fqName: pkg + [ctx.interner.intern(name)]).filter {
                sema.symbols.externalLinkName(for: $0) == link
            }
            try #require(ids.count == 1)
            let id = try #require(ids.first)
            let symbol = try #require(sema.symbols.symbol(id))
            let signature = try #require(sema.symbols.functionSignature(for: id))
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == result)
            #expect(signature.typeParameterSymbols.count == 1)
            #expect(signature.reifiedTypeParameterIndices == [0])
            #expect(signature.typeParameterUpperBoundsList == [[bound]])
            if mode == "source" {
                #expect(sema.symbols.isSourceBackedSymbol(id))
                #expect(!symbol.flags.contains(.synthetic))
                #expect(symbol.flags.contains(.inlineFunction))
            } else if mode == "artifact" {
                #expect(sema.symbols.isImportedStdlibSymbol(id))
            } else {
                #expect(symbol.flags.contains(.synthetic))
            }
        }
        let functions = findAllKIRFunctions(in: module)
        for name in ["narrow", "medium", "word", "wide", "aggregate", "enumeration", "forwarded", "explicitWidening"] {
            let fn = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = fn.body.filter { instruction in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction else { return false }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                guard link == "kk_cinterop_alignof" else { return false }
                #expect(args.count == 1)
                #expect(!canThrow)
                return true
            }
            #expect(calls.count == 1)
        }
        let inferred = try #require(ctx.symbol("inferred"))
        #expect(sema.symbols.functionSignature(for: inferred)?.returnType == sema.types.intType)
    }

    @Test(arguments: [false, true])
    func alignOfRejectsOldImplicitLongAndNonVariable(sourceOwned: Bool) throws {
        for body in ["fun bad(): Long = alignOf<IntVar>()", "fun bad(): Int = alignOf<String>()"] {
            let path = "/virtual/align-of-invalid.kt"
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
            try addFixture(to: ctx, sourceOwned: sourceOwned)
            _ = ctx.sourceManager.addFile(path: path, contents: Data("""
                @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
                import kotlinx.cinterop.*
                \(body)
                """.utf8))
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError)
            if body.contains("String>()") {
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-BOUND" })
            }
        }
    }
}
