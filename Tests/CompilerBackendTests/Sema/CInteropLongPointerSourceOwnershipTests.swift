@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CInteropLongPointerSourceOwnershipTests {
    private let program = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointed
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.LongVar
        import kotlinx.cinterop.toCPointer
        import kotlinx.cinterop.toCPointer as fromAddress
        fun word(raw: Long): CPointer<IntVar>? = raw.toCPointer<IntVar>()
        fun wide(raw: Long): CPointer<LongVar>? = raw.fromAddress()
        fun zero(): CPointer<IntVar>? = 0L.toCPointer<IntVar>()
        public inline fun <reified T : CPointed> forwarded(raw: Long): CPointer<T>? = raw.toCPointer<T>()
        """
    private func addFixture(to ctx: CompilationContext, authored: Bool) throws {
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let annotations = try #require(bundled.first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        if authored {
            let source = try #require(bundled.first { $0.path.hasSuffix("/cinterop/LongPointer.kt") })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: ["bare", "source", "artifact", "legacyArtifact"])
    func longPointerSelectsOrdinaryDeclarationAndExactToken(mode: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("LongPointer.kklib")
        let authored = mode == "source" || mode == "artifact"
        let imported = mode == "artifact" || mode == "legacyArtifact"
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "LongPointer", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addFixture(to: producer, authored: authored)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent("metadata.bin")))
                .filter { $0.kind == .function && $0.fqName == "kotlinx.cinterop.toCPointer" }
            if authored {
                let record = try #require(records.first)
                #expect(records.count == 1)
                #expect(record.externalLinkName == "kk_long_to_cpointer")
                #expect(record.visibility == .public)
                #expect(record.callableBodyOrigin == .noSourceBody)
                #expect(!record.isInline)
                #expect(record.reifiedTypeParameterIndices.isEmpty)
                #expect(record.callableTypeParameterSignatures.count == 1)
                #expect(record.typeParameterUpperBoundsSignatures.count == 1)
                #expect(record.typeParameterUpperBoundsSignatures.first?.isEmpty == false)
            } else {
                // Current-format legacy producer may omit source-absent
                // bootstrap declarations. Any preserved entry must retain
                // the historical link and non-reified signature.
                #expect(records.count <= 1)
                #expect(records.allSatisfy { $0.externalLinkName == "kk_long_to_cpointer" && $0.reifiedTypeParameterIndices.isEmpty })
                print("LEGACY_LONG_POINTER_RECORDS=\(records.count)")
            }
        }
        let path = "/virtual/long-pointer-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(program.utf8))
        if !imported { try addFixture(to: ctx, authored: authored) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "toCPointer"].map(ctx.interner.intern)
        let linked = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.externalLinkName(for: $0) == "kk_long_to_cpointer"
        }
        try #require(linked.count == 1)
        let id = try #require(linked.first)
        let record = try #require(sema.symbols.symbol(id))
        if mode == "source" {
            #expect(record.declSite != nil)
            #expect(!record.flags.contains(.synthetic))
            #expect(!record.flags.contains(.inlineFunction))
        } else if mode == "artifact" {
            #expect(sema.symbols.isImportedStdlibSymbol(id))
        } else {
            #expect(record.flags.contains(.synthetic))
        }
        let sig = try #require(sema.symbols.functionSignature(for: id))
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let bound = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        #expect(sig.receiverType == sema.types.longType)
        #expect(sig.parameterTypes.isEmpty)
        #expect(sig.reifiedTypeParameterIndices.isEmpty)
        #expect(sig.typeParameterUpperBoundsList == [[bound]])
        let binder = try #require(sig.typeParameterSymbols.first)
        let element = sema.types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        #expect(sig.returnType == sema.types.make(.classType(ClassType(classSymbol: pointer,
            args: [.invariant(element)], nullability: .nullable))))
        let kir = try #require(ctx.kir)
        for (name, elementName) in [("word", "IntVar"), ("wide", "LongVar"), ("zero", "IntVar"), ("forwarded", "")] {
            let fn = try #require(findAllKIRFunctions(in: kir).first { ctx.interner.resolve($0.name) == name })
            let calls = fn.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction else { return nil }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                guard link == "kk_long_to_cpointer" else { return nil }
                #expect(symbol == id)
                #expect(!canThrow)
                return args
            }
            #expect(calls.count == 1)
            let args = try #require(calls.first)
            try #require(args.count == 2)
            if !elementName.isEmpty {
                let concrete = try #require(ctx.symbol("kotlinx.cinterop.\(elementName)"))
                let concreteType = sema.types.make(.classType(ClassType(classSymbol: concrete, args: [], nullability: .nonNull)))
                let token = RuntimeTypeCheckToken.encode(type: concreteType, sema: sema, interner: ctx.interner)
                #expect(fn.body.contains { instruction in
                    guard case let .constValue(result, .intLiteral(value)) = instruction else { return false }
                    return result == args[1] && value == token
                })
            } else {
                let caller = try #require(sema.symbols.functionSignature(for: fn.symbol))
                let parameter = try #require(caller.typeParameterSymbols.first)
                let witness = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter)
                #expect(fn.params.contains { $0.symbol == witness })
                #expect(kir.arena.expr(args[1]) == .symbolRef(witness))
            }
        }
    }

    @Test(arguments: ["bound", "link", "return", "receiver", "user"])
    func distinctOrdinaryDeclarationCannotClaimCompatibility(variant: String) throws {
        let path = "/virtual/long-pointer-other.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object,
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        try addFixture(to: ctx, authored: false)
        let bound = variant == "bound" ? "CVariable" : "CPointed"
        let link = variant == "link" ? "kk_interpret_cpointer" : "kk_long_to_cpointer"
        let result = variant == "return" ? "CPointer<T>" : "CPointer<T>?"
        let receiver = variant == "receiver" ? "Int" : "Long"
        let declaration = """
            @file:OptIn(ExperimentalForeignApi::class)
            package kotlinx.cinterop
            import kotlin.internal.KsSymbolName
            @KsSymbolName("\(link)")
            public external fun <T : \(bound)> \(receiver).toCPointer(): \(result)
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(declaration.utf8),
            origin: variant == "user" ? .user : .bundledStdlib)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "toCPointer"].map(ctx.interner.intern)
        let functions = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.symbol($0)?.kind == .function }
        let fallback = try #require(functions.first { id in
            let info = sema.symbols.symbol(id)
            return info?.flags.contains(.synthetic) == true && info?.declSite == nil
                && sema.symbols.externalLinkName(for: id) == "kk_long_to_cpointer"
        })
        let ordinary = try #require(functions.first { sema.symbols.symbol($0)?.declSite != nil })
        #expect(!sema.symbols.symbol(ordinary)!.flags.contains(.synthetic))
        let fallbackSig = try #require(sema.symbols.functionSignature(for: fallback))
        let ordinarySig = try #require(sema.symbols.functionSignature(for: ordinary))
        #expect(fallbackSig.typeParameterSymbols != ordinarySig.typeParameterSymbols)
        #expect(fallbackSig.receiverType == sema.types.longType)
        #expect(sema.types.nullability(of: fallbackSig.returnType) == .nullable)
        #expect(fallbackSig.reifiedTypeParameterIndices.isEmpty)
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let pointedType = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        #expect(fallbackSig.typeParameterUpperBoundsList == [[pointedType]])
        if variant == "bound" {
            let variable = try #require(ctx.symbol("kotlinx.cinterop.CVariable"))
            let variableType = sema.types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
            #expect(ordinarySig.typeParameterUpperBoundsList == [[variableType]])
        }
        if variant == "link" { #expect(sema.symbols.externalLinkName(for: ordinary) == link) }
        if variant == "return" { #expect(sema.types.nullability(of: ordinarySig.returnType) == .nonNull) }
        if variant == "receiver" { #expect(ordinarySig.receiverType == sema.types.intType) }
        if variant == "user" { #expect(ctx.diagnostics.hasError) }
    }

    @Test(arguments: [false, true])
    func ordinarySourceRetainsExplicitErasedWitnessDiagnostic(imported: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("LongPointer.kklib")
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "LongPointer", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addFixture(to: producer, authored: true)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/long-pointer-erased-source.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointed
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.toCPointer
            fun <T : CPointed> erased(raw: Long): CPointer<T>? = raw.toCPointer<T>()
            """.utf8))
        if !imported { try addFixture(to: ctx, authored: true) }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try BuildKIRPhase().run(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-KIR-RESULT-TOKEN" })
    }

}
