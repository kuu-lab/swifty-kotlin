@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CInteropInterpretPointerOwnershipTests {
    private let program = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointed
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.LongVar
        import kotlinx.cinterop.NativePtr
        import kotlinx.cinterop.interpretCPointer
        import kotlinx.cinterop.nativeNullPtr
        fun word(raw: NativePtr): CPointer<IntVar> = interpretCPointer<IntVar>(raw)
        fun wide(raw: NativePtr): CPointer<LongVar> = interpretCPointer<LongVar>(rawPtr = raw)
        fun zero(): CPointer<IntVar> = interpretCPointer<IntVar>(nativeNullPtr())
        public inline fun <reified T : CPointed> forwarded(raw: NativePtr): CPointer<T> = interpretCPointer<T>(raw)
        """

    private func addFixture(to ctx: CompilationContext, authored: Bool) throws {
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let annotations = try #require(bundled.first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        if authored {
            let source = try #require(bundled.first { $0.path.hasSuffix("/cinterop/InterpretPointer.kt") })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: ["bare", "source", "artifact", "legacyArtifact"])
    func interpretPointerUsesExactLegacySignature(mode: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("InterpretPointer.kklib")
        let authored = mode == "source" || mode == "artifact"
        let imported = mode == "artifact" || mode == "legacyArtifact"
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "InterpretPointer", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addFixture(to: producer, authored: authored)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/interpret-pointer-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(program.utf8))
        if !imported { try addFixture(to: ctx, authored: authored) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "interpretCPointer"].map(ctx.interner.intern)
        let linked = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.externalLinkName(for: $0) == "kk_interpret_cpointer"
        }
        try #require(linked.count == 1)
        let id = try #require(linked.first)
        let record = try #require(sema.symbols.symbol(id))
        if mode == "source" {
            #expect(record.declSite != nil)
            #expect(!record.flags.contains(.synthetic))
        } else if mode == "artifact" {
            #expect(sema.symbols.isImportedStdlibSymbol(id))
        } else {
            #expect(record.flags.contains(.synthetic))
        }
        let sig = try #require(sema.symbols.functionSignature(for: id))
        let raw = try #require(ctx.symbol("kotlinx.cinterop.NativePtr"))
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let rawType = sema.types.make(.classType(ClassType(classSymbol: raw, args: [], nullability: .nonNull)))
        let bound = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        #expect(sig.parameterTypes == [rawType])
        #expect(sig.reifiedTypeParameterIndices == [0])
        #expect(sig.typeParameterUpperBoundsList == [[bound]])
        let binder = try #require(sig.typeParameterSymbols.first)
        let element = sema.types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        #expect(sig.returnType == sema.types.make(.classType(ClassType(classSymbol: pointer,
            args: [.invariant(element)], nullability: .nonNull))))
        let kir = try #require(ctx.kir)
        for (name, elementName) in [("word", "IntVar"), ("wide", "LongVar"), ("zero", "IntVar"), ("forwarded", "")] {
            let fn = try #require(findAllKIRFunctions(in: kir).first { ctx.interner.resolve($0.name) == name })
            let calls = fn.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction else { return nil }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                guard link == "kk_interpret_cpointer" else { return nil }
                #expect(args.count == 2)
                #expect(!canThrow)
                return args
            }
            #expect(calls.count == 1)
            let args = try #require(calls.first)
            if args.count == 2 && !elementName.isEmpty {
                let elementSymbol = try #require(ctx.symbol("kotlinx.cinterop.\(elementName)"))
                let concreteElement = sema.types.make(.classType(ClassType(classSymbol: elementSymbol,
                    args: [], nullability: .nonNull)))
                let token = RuntimeTypeCheckToken.encode(type: concreteElement, sema: sema, interner: ctx.interner)
                #expect(fn.body.contains { instruction in
                    guard case let .constValue(result, .intLiteral(value)) = instruction else { return false }
                    return result == args[1] && value == token
                })
            }
        }
    }

    @Test(arguments: ["bound", "link", "label", "user"])
    func unrelatedOrdinaryHeaderCannotClaimCompatibilityABI(variant: String) throws {
        let path = "/virtual/interpret-pointer-other.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object,
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        try addFixture(to: ctx, authored: false)
        let bound = variant == "bound" ? "CVariable" : "CPointed"
        let link = variant == "link" ? "kk_long_to_cpointer" : "kk_interpret_cpointer"
        let label = variant == "label" ? "rawValue" : "rawPtr"
        let declaration = """
            @file:OptIn(ExperimentalForeignApi::class)
            package kotlinx.cinterop
            import kotlin.internal.KsSymbolName
            @KsSymbolName("\(link)")
            public external inline fun <reified T : \(bound)> interpretCPointer(\(label): NativePtr): CPointer<T>
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(declaration.utf8),
            origin: variant == "user" ? .user : .bundledStdlib)
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "interpretCPointer"].map(ctx.interner.intern)
        let functions = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.symbol($0)?.kind == .function }
        let fallback = try #require(functions.first { id in
            let info = sema.symbols.symbol(id)
            return info?.flags.contains(.synthetic) == true && info?.declSite == nil
                && sema.symbols.externalLinkName(for: id) == "kk_interpret_cpointer"
        })
        let ordinary = try #require(functions.first { sema.symbols.symbol($0)?.declSite != nil })
        #expect(!sema.symbols.symbol(ordinary)!.flags.contains(.synthetic))
        let fallbackSig = try #require(sema.symbols.functionSignature(for: fallback))
        let ordinarySig = try #require(sema.symbols.functionSignature(for: ordinary))
        #expect(fallbackSig.typeParameterSymbols != ordinarySig.typeParameterSymbols)
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let pointedType = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        #expect(fallbackSig.typeParameterUpperBoundsList == [[pointedType]])
        if variant == "bound" {
            let variable = try #require(ctx.symbol("kotlinx.cinterop.CVariable"))
            let variableType = sema.types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
            #expect(ordinarySig.typeParameterUpperBoundsList == [[variableType]])
        }
        if variant == "link" {
            #expect(sema.symbols.externalLinkName(for: ordinary) == link)
        }
        if variant == "label" {
            let parameter = try #require(ordinarySig.valueParameterSymbols.first)
            #expect(sema.symbols.symbol(parameter)?.name == ctx.interner.intern("rawValue"))
        }
        if variant == "user" {
            #expect(ctx.diagnostics.hasError)
        }
    }

}
