@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerUTF8PartialOwnershipTests {
    private static let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.ByteVar
        import kotlinx.cinterop.ShortVar
        import kotlinx.cinterop.UShortVar
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.toKString as decode
        fun utf8(p: CPointer<ByteVar>): String = p.decode()
        fun utf16(p: CPointer<ShortVar>): String = p.decode()
        fun unsignedUtf16(p: CPointer<UShortVar>): String = p.decode()
        """

    private func addFixture(to ctx: CompilationContext, includeUTF8: Bool, includeUTF16: Bool = true) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        var suffixes = ["/internal/Annotations.kt"]
        if includeUTF16 { suffixes.append("/cinterop/CPointerWideStringConversions.kt") }
        if includeUTF8 { suffixes.append("/cinterop/CPointerConversions.kt") }
        for suffix in suffixes {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: [false, true])
    func sourceOverloadsOnlySuppressTheirOwnExactFallback(includeUTF8: Bool) throws {
        let path = "/virtual/partial-utf8-source.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try addFixture(to: ctx, includeUTF8: includeUTF8)
        try runToKIR(ctx)
        try verify(ctx, utf8Source: includeUTF8, wideSource: true, imported: false)
    }

    @Test
    func bareOwnershipUsesAllDistinctRuntimeFallbacks() throws {
        let path = "/virtual/bare-utf8.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(ctx)
        try verify(ctx, utf8Source: false, wideSource: false, imported: false)
    }

    @Test(arguments: [false, true])
    func partialArtifactSuppressesOnlyExactImportedUTF8(includeUTF8: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerDecoders.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "PointerDecoders", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
        try addFixture(to: producer, includeUTF8: includeUTF8)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError)
        try CodegenPhase().run(producer)
        let path = "/virtual/partial-utf8-consumer.kt"
        let consumer = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: library.path)
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(consumer)
        // A newly produced partial artifact also serializes the exact
        // fallback when the source did not own it. Verify the producer
        // provenance separately; the consumer must import one declaration.
        try verifyProducer(producer, utf8Source: includeUTF8)
        try verify(consumer, utf8Source: true, wideSource: true, imported: true)
    }

    private func verifyProducer(_ ctx: CompilationContext, utf8Source: Bool) throws {
        let sema = try #require(ctx.sema)
        let candidates = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "toKString"].map(ctx.interner.intern))
            .filter { sema.symbols.externalLinkName(for: $0) == "kk_cpointer_toKString" }
        #expect(candidates.count == 1)
        let candidate = try #require(candidates.first)
        #expect(sema.symbols.isSourceBackedSymbol(candidate) == utf8Source)
    }

    @Test
    func distinctReceiverProofNeedsDeclaredArityAndInvariantConcreteArguments() {
        let types = TypeSystem()
        let owner = SymbolID(rawValue: 100)
        let parameter = SymbolID(rawValue: 101)
        func receiver(_ argument: TypeArg) -> TypeID {
            types.make(.classType(ClassType(classSymbol: owner, args: [argument], nullability: .nonNull)))
        }
        let first = receiver(.invariant(types.intType))
        let second = receiver(.invariant(types.stringType))

        #expect(!types.areDistinctConcreteInvariantExtensionReceivers(first, second))
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(first), ordinary: first))
        types.setNominalTypeParameterSymbols([parameter], for: owner)
        // A declared arity with no variance list uses the canonical default
        // invariant semantics; missing *declaration arity* was not evidence.
        #expect(types.areDistinctConcreteInvariantExtensionReceivers(first, second))
        #expect(!types.areDistinctConcreteInvariantExtensionReceivers(first, first))
        #expect(!types.areDistinctConcreteInvariantExtensionReceivers(first, receiver(.out(types.stringType))))
        #expect(!types.areDistinctConcreteInvariantExtensionReceivers(first, receiver(.star)))
        #expect(types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(first), ordinary: first))
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(first), ordinary: second))
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.withNullability(.platformType, for: first), ordinary: first))
        let projected = receiver(.out(types.intType))
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(projected), ordinary: projected))
        let platformArgument = receiver(.invariant(types.withNullability(.platformType, for: types.stringType)))
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(platformArgument), ordinary: platformArgument))
        let paramType = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let generic = receiver(.invariant(paramType))
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(generic), ordinary: generic))
        let starred = receiver(.star)
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(starred), ordinary: starred))
        #expect(!types.areDistinctConcreteInvariantExtensionReceivers(first, receiver(.invariant(paramType))))
        types.setNominalTypeParameterVariances([.out], for: owner)
        #expect(!types.areDistinctConcreteInvariantExtensionReceivers(first, second))
        #expect(!types.isConcreteNullableReceiverSpecialization(fallback: types.makeNullable(first), ordinary: first))
    }

    @Test
    func distinctConcreteReceiverSurvivesAndSameReceiverShadows() throws {
        let path = "/virtual/linked-concrete-extension-control.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try addFixture(to: ctx, includeUTF8: false, includeUTF16: false)
        _ = ctx.sourceManager.addFile(path: "/virtual/partial-pointer-plus.kt", contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop
            @kotlin.internal.KsSymbolName("kk_cpointer_plus")
            public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>?
            """.utf8), origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: "/virtual/user-decode.kt", contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop
            public fun CPointer<ByteVar>.toKString(): String = "custom"
            """.utf8))
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.ByteVar
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.plus as advance
            import kotlinx.cinterop.toKString as decode
            fun byteAdvance(p: CPointer<ByteVar>): CPointer<ByteVar>? = p.advance(1)
            fun intAdvance(p: CPointer<IntVar>): CPointer<IntVar>? = p.advance(1)
            fun customDecode(p: CPointer<ByteVar>): String = p.decode()
            """.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (name, source) in [("byteAdvance", false), ("intAdvance", true)] {
            let user = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            #expect(user.body.contains { instruction in
                guard case let .call(symbol?, callee, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == "kk_cpointer_plus"
                    && sema.symbols.isSourceBackedSymbol(symbol) == source
            })
        }
        let user = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == "customDecode" })
        #expect(user.body.contains { instruction in
            guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
            return sema.symbols.symbol(symbol)?.fqName == ["kotlinx", "cinterop", "toKString"].map(ctx.interner.intern)
                && sema.symbols.isSourceBackedSymbol(symbol)
                && sema.symbols.externalLinkName(for: symbol) == nil
        })
    }

    private func verify(_ ctx: CompilationContext, utf8Source: Bool, wideSource: Bool, imported: Bool) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("toKString") })
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let name = ["kotlinx", "cinterop", "toKString"].map(ctx.interner.intern)
        let candidates = sema.symbols.lookupAll(fqName: name)
        for (function, owner, link, fromSource) in [
            ("utf8", "ByteVarOf", "kk_cpointer_toKString", utf8Source),
            ("utf16", "ShortVar", "kk_cpointer_toKStringFromUtf16", wideSource),
            ("unsignedUtf16", "UShortVar", "kk_cpointer_toKStringFromUtf16", wideSource),
        ] {
            let element = try #require(ctx.symbol("kotlinx.cinterop.\(owner)"))
            let elementType = sema.types.make(.classType(ClassType(classSymbol: element, args: owner == "ByteVarOf" ? [.invariant(sema.types.byteType)] : [], nullability: .nonNull)))
            let receiverType = sema.types.make(.classType(ClassType(classSymbol: pointer, args: [.invariant(elementType)], nullability: .nonNull)))
            let matches = candidates.filter { symbol in
                guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                return signature.receiverType == receiverType && signature.parameterTypes.isEmpty && signature.returnType == sema.types.stringType
            }
            #expect(matches.count == 1)
            let callee = try #require(matches.first)
            #expect(sema.symbols.externalLinkName(for: callee) == link)
            #expect(sema.symbols.isSourceBackedSymbol(callee) == fromSource)
            #expect(sema.symbols.isImportedStdlibSymbol(callee) == (imported && fromSource))
            let user = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == function })
            #expect(user.body.contains { instruction in
                guard case let .call(symbol, calleeName, arguments, _, canThrow, _, _, _) = instruction else { return false }
                return symbol == callee && ctx.interner.resolve(calleeName) == link && arguments.count == 1 && !canThrow
            })
        }
    }
}
