@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerPointedSourceOwnershipTests {
    private static let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.CPointed
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.LongVar
        import kotlinx.cinterop.UByteVar
        import kotlinx.cinterop.CPointerVar
        import kotlinx.cinterop.CPointerVarOf
        import kotlinx.cinterop.reinterpret
        typealias uint8_tVar = UByteVar
        open class Stream {
            open fun getBuffer(buffer: CPointer<CPointerVar<uint8_tVar>>?, length: CPointer<LongVar>?): Boolean = false
        }
        class Input : Stream() {
            override fun getBuffer(buffer: CPointer<CPointerVar<uint8_tVar>>?, length: CPointer<LongVar>?): Boolean = true
        }
        fun nested(p: CPointer<CPointerVar<uint8_tVar>>): CPointerVarOf<CPointer<UByteVar>> = p.pointed
        fun typed(p: CPointer<IntVar>): IntVar = p.pointed
        fun <T : CPointed> generic(p: CPointer<T>): T = p.pointed
        fun safe(p: CPointer<IntVar>?): IntVar? = p?.pointed
        fun reference(): (CPointer<IntVar>) -> IntVar = CPointer<IntVar>::pointed
        fun cast(p: CPointer<IntVar>): CPointer<LongVar> = p.reinterpret<LongVar>()
        """

    private func addFixture(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/CPointer.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: [false, true])
    func bareAndSourcePointed(bundled: Bool) throws {
        let path = "/virtual/cpointer-pointed.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        if bundled { try addFixture(to: ctx) }
        try runToKIR(ctx)
        try verify(ctx, source: bundled, imported: false)
    }

    @Test(arguments: ["CPointer<Int>", "CPointerVar<Int>"])
    func rejectsNonPointedSourceTypeArgument(type: String) throws {
        let path = "/virtual/cpointer-invalid-pointed.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let source = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.CPointerVar
        fun invalid(p: \(type)) {}
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try addFixture(to: ctx)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-BOUND" })
    }

    @Test
    func partialArtifactKeepsPointedNativeABIOwnership() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerPointed.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "PointerPointed", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
        try addFixture(to: producer)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        let path = "/virtual/cpointer-pointed-consumer.kt"
        let consumer = makeCompilationContext(inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("Consumer.ll").path, includeStdlib: false, stdlibLibraryPath: library.path)
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(consumer)
        try verify(consumer, source: true, imported: true)
        try LoweringPhase().run(consumer)
        try CodegenPhase().run(consumer)
        let llvm = try String(contentsOfFile: try #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        #expect(llvm.split(separator: "\n").contains { $0.contains("call ") && $0.contains("@kk_cpointer_pointed(") })
    }

    private func verify(_ ctx: CompilationContext, source: Bool, imported: Bool) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let ownerFQName = ["kotlinx", "cinterop", "CPointer"].map(interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
        let cPointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let cPointedType = sema.types.make(.classType(ClassType(classSymbol: cPointed, args: [], nullability: .nonNull)))
        let parameters = sema.types.nominalTypeParameterSymbols(for: owner)
        #expect(parameters.count == 1)
        let parameter = try #require(parameters.first)
        let parameterType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        if imported {
            #expect(sema.types.nominalTypeParameterUpperBounds(for: owner) == [[cPointedType]])
        } else {
            #expect(sema.symbols.typeParameterUpperBounds(for: parameter) == [cPointedType])
        }
        let properties = sema.symbols.lookupAll(fqName: ownerFQName + [interner.intern("pointed")]).filter { sema.symbols.symbol($0)?.kind == .property }
        #expect(properties.count == 1)
        let property = try #require(properties.first)
        #expect(sema.symbols.parentSymbol(for: property) == owner)
        #expect(sema.symbols.propertyType(for: property) == parameterType)
        #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == false)
        #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
        #expect(sema.symbols.externalLinkName(for: property) == "kk_cpointer_pointed")
        #expect(sema.symbols.isSourceBackedSymbol(property) == source)
        #expect(sema.symbols.isImportedStdlibSymbol(property) == imported)
        for name in ["typed", "generic", "safe"] {
            let function = try #require(findAllKIRFunctions(in: module).first { interner.resolve($0.name) == name })
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
                return symbol == property && interner.resolve(callee) == "kk_cpointer_pointed" && arguments.count == 1 && !canThrow
            })
        }
        let referenceGetter = sema.symbols.extensionPropertyGetterAccessor(for: property) ?? property
        #expect(findAllKIRFunctions(in: module).contains { function in
            let name = interner.resolve(function.name)
            guard name == "get" || name.hasPrefix("kk_lambda_property_getter_") else { return false }
            return function.body.contains { instruction in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == referenceGetter && interner.resolve(callee) == "kk_cpointer_pointed" && arguments.count == 1
            }
        })
        let cast = try #require(findAllKIRFunctions(in: module).first { interner.resolve($0.name) == "cast" })
        #expect(cast.body.contains { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(callee) == "kk_cpointer_reinterpret" && arguments.count == 2
        })
    }
}
