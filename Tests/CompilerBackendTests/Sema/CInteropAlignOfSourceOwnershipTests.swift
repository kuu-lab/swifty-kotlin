@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CInteropAlignOfSourceOwnershipTests {
    @Test(arguments: ["sizeOf", "alignOf"], [false, true])
    func missingLayoutRowKeepsOrdinaryOverloadBinder(name: String, occupied: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: interner)
        let variable = phase.ensureClassSymbol(named: "CVariable", in: pkg, symbols: symbols, interner: interner)
        let primitive = phase.ensureClassSymbol(named: "CPrimitiveVar", in: pkg, symbols: symbols, interner: interner)
        let bound = types.make(.classType(ClassType(classSymbol: variable)))
        let narrower = types.make(.classType(ClassType(classSymbol: primitive)))
        let functionName = interner.intern(name)
        let fqName = pkg + [functionName]
        let tName = interner.intern("T")
        let original = fqName + [tName]
        let link = name == "sizeOf" ? "kk_cinterop_sizeof" : "kk_cinterop_alignof"
        let result = name == "sizeOf" ? types.longType : types.intType
        var ordinary: (owner: SymbolID, binder: SymbolID, reserved: SymbolID, signature: FunctionSignature)?
        if occupied {
            let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
            let range = SourceRange(start: location, end: location)
            let owner = symbols.define(kind: .function, name: functionName, fqName: fqName,
                                       declSite: range, visibility: .public)
            let binder = symbols.define(kind: .typeParameter, name: tName, fqName: original,
                                        declSite: range, visibility: .private)
            let reserved = symbols.define(kind: .typeParameter, name: tName,
                fqName: original + [interner.intern("$compat0")], declSite: nil, visibility: .private)
            symbols.setParentSymbol(owner, for: binder)
            symbols.setTypeParameterUpperBounds([narrower], for: binder)
            symbols.setTypeParameterUpperBounds([narrower], for: reserved)
            let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            let signature = FunctionSignature(parameterTypes: [element], returnType: result,
                typeParameterSymbols: [binder], typeParameterUpperBoundsList: [[narrower]])
            symbols.setFunctionSignature(signature, for: owner)
            ordinary = (owner, binder, reserved, signature)
        }
        let sourceManager = SourceManager()
        var previous: (owner: SymbolID, binder: SymbolID, count: Int)?
        for _ in 0 ..< 2 {
            phase.registerMissingCInteropPointerFallbacks(
                symbols: symbols, types: types, interner: interner, sourceManager: sourceManager
            )
            let candidates = symbols.lookupAll(fqName: fqName)
            #expect(candidates.count == (occupied ? 2 : 1))
            if let ordinary {
                #expect(symbols.parentSymbol(for: ordinary.binder) == ordinary.owner)
                #expect(symbols.typeParameterUpperBounds(for: ordinary.binder) == [narrower])
                #expect(symbols.symbol(ordinary.binder)?.flags.isEmpty == true)
                #expect(symbols.functionSignature(for: ordinary.owner) == ordinary.signature)
                #expect(symbols.externalLinkName(for: ordinary.owner) == nil)
                #expect(symbols.parentSymbol(for: ordinary.reserved) == nil)
                #expect(symbols.typeParameterUpperBounds(for: ordinary.reserved) == [narrower])
            }
            let fallback = try #require(candidates.first { symbols.externalLinkName(for: $0) == link })
            let signature = try #require(symbols.functionSignature(for: fallback))
            let binder = try #require(signature.typeParameterSymbols.first)
            #expect(symbols.parentSymbol(for: binder) == fallback)
            #expect(symbols.typeParameterUpperBounds(for: binder) == [bound])
            #expect(symbols.symbol(binder)?.flags.contains([.synthetic, .reifiedTypeParameter]) == true)
            let expected = occupied ? original + [interner.intern("$compat1")] : original
            #expect(symbols.symbol(binder)?.fqName == expected)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == result)
            #expect(signature.reifiedTypeParameterIndices == [0])
            #expect(signature.typeParameterUpperBoundsList == [[bound]])
            if let previous {
                #expect(fallback == previous.owner)
                #expect(binder == previous.binder)
                #expect(symbols.count == previous.count)
            }
            previous = (fallback, binder, symbols.count)
        }
    }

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
