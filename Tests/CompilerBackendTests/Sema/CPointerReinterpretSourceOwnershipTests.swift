@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerReinterpretSourceOwnershipTests {
    private let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.CPointed
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.LongVar
        typealias LongAlias = LongVar
        fun cast(p: CPointer<IntVar>): CPointer<LongVar> = p.reinterpret<LongVar>()
        fun alias(p: CPointer<IntVar>): CPointer<LongAlias> = p.reinterpret<LongAlias>()
        fun inferred(p: CPointer<LongVar>): CPointer<IntVar> = p.reinterpret()
        fun safe(p: CPointer<IntVar>?): CPointer<LongVar>? = p?.reinterpret<LongVar>()
        fun CPointer<IntVar>.implicitCast(): CPointer<LongVar> = reinterpret<LongVar>()
        inline fun <reified R : CPointed> forward(p: CPointer<IntVar>): CPointer<R> = p.reinterpret<R>()
        """

    private func addFixture(to ctx: CompilationContext, legacy: Bool = false) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/CPointer.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            var contents = source.contents
            if legacy && suffix.hasSuffix("/CPointer.kt") {
                // Exact earlier source, before the linked reinterpret declaration.
                let current = try #require(String(data: contents, encoding: .utf8))
                let member = """

                    @KsSymbolName("kk_cpointer_reinterpret")
                    public external inline fun <reified R : CPointed> reinterpret(): CPointer<R>

                """
                try #require(current.contains(member))
                contents = Data(current.replacingOccurrences(of: member, with: "").utf8)
            }
            _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: ["bare", "source", "artifact", "legacyArtifact"])
    func reinterpretHasExactOrdinaryOwnerAndToken(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Reinterpret.kklib")
        let imported = mode == "artifact" || mode == "legacyArtifact"
        if imported {
            let producer = makeCompilationContext(
                inputs: [], moduleName: "Reinterpret", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true
            )
            try addFixture(to: producer, legacy: mode == "legacyArtifact")
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            let producerSema = try #require(producer.sema)
            let name = ["kotlinx", "cinterop", "CPointer", "reinterpret"].map(producer.interner.intern)
            let linked = producerSema.symbols.lookupAll(fqName: name).filter {
                producerSema.symbols.externalLinkName(for: $0) == "kk_cpointer_reinterpret"
            }
            try #require(linked.count == 1)
            let linkedID = try #require(linked.first)
            let declaration = try #require(producerSema.symbols.symbol(linkedID))
            #expect((declaration.declSite != nil) == (mode == "artifact"))
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(
                with: Data(contentsOf: library.appendingPathComponent("manifest.json"))
            ) as? [String: Any])
            let metadataPath = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadataPath)))
            let members = records.filter { $0.fqName == "kotlinx.cinterop.CPointer.reinterpret" && $0.kind == .function }
            if mode == "artifact" {
                try #require(members.count == 1)
                let record = try #require(members.first)
                #expect((record.externalLinkName ?? record.mangledName) == "kk_cpointer_reinterpret")
                #expect(record.arity == 0)
                #expect(!record.isInline) // Runtime-linked external has no emitted Kotlin inline body.
                #expect(record.callableBodyOrigin == .noSourceBody)
                #expect(record.callableTypeParameterSignatures.count == 2)
                #expect(record.reifiedTypeParameterIndices == [1])
                #expect(!record.canThrow)
            } else {
                // Late bootstrap declarations are not exported as precomputed
                // members. This source-absent artifact must demand the fallback.
                #expect(members.isEmpty)
            }
        }
        let path = "/virtual/cpointer-reinterpret.kt"
        let ctx = makeCompilationContext(
            inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("Consumer.ll").path,
            includeStdlib: false, stdlibLibraryPath: imported ? library.path : nil
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
        if mode == "source" { try addFixture(to: ctx) }
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let owner = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let bound = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let fqName = ["kotlinx", "cinterop", "CPointer", "reinterpret"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.symbol($0)?.kind == .function
        }
        #expect(declarations.count == 1)
        let chosen = try #require(declarations.first)
        let declaration = try #require(sema.symbols.symbol(chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(sema.symbols.parentSymbol(for: chosen) == owner)
        #expect(sema.symbols.externalLinkName(for: chosen) == "kk_cpointer_reinterpret")
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.typeParameterSymbols.count == 2)
        #expect(signature.typeParameterSymbols.first == sema.types.nominalTypeParameterSymbols(for: owner).first)
        #expect(signature.classTypeParameterCount == 1)
        #expect(signature.reifiedTypeParameterIndices == [1])
        #expect(signature.typeParameterUpperBoundsList == [[bound], [bound]])
        #expect(!signature.canThrow)
        #expect(!signature.isSuspend)
        if mode == "source" {
            #expect(declaration.declSite != nil)
            #expect(!declaration.flags.contains(.synthetic))
        } else if mode == "bare" || mode == "legacyArtifact" {
            #expect(declaration.declSite == nil)
            #expect(declaration.flags.contains(.synthetic))
            let isImported = sema.symbols.isImportedStdlibSymbol(chosen)
            #expect(!isImported)
        } else {
            let isImported = sema.symbols.isImportedStdlibSymbol(chosen)
            #expect(isImported)
        }

        var tokens: [String: Int64] = [:]
        for name in ["cast", "alias", "inferred", "safe", "implicitCast", "forward"] {
            let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, arguments, _, throwing, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_cpointer_reinterpret"
                else { return nil }
                #expect(symbol == chosen)
                #expect(!throwing)
                return arguments
            }
            #expect(calls.count == 1, "\(name)")
            let arguments = try #require(calls.first)
            try #require(arguments.count == 2)
            if name == "forward" {
                let forwardSig = try #require(sema.symbols.functionSignature(for: function.symbol))
                let methodBinder = try #require(forwardSig.typeParameterSymbols.first)
                let expected = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: methodBinder)
                #expect(module.arena.expr(arguments[1]) == .symbolRef(expected))
            } else {
                guard case let .classType(result) = sema.types.kind(of: function.returnType) else {
                    Issue.record("Expected CPointer result for \(name)")
                    continue
                }
                let pointee = try #require(result.args.first?.projectionComponents.type)
                let expected = RuntimeTypeCheckToken.encode(type: pointee, sema: sema, interner: ctx.interner)
                #expect(expected != 0)
                #expect(module.arena.expr(arguments[1]) == .intLiteral(expected), "\(name)")
                tokens[name] = expected
            }
        }
        #expect(tokens["cast"] == tokens["alias"])
        #expect(tokens["cast"] == tokens["safe"])
        #expect(tokens["cast"] == tokens["implicitCast"])
        #expect(tokens["cast"] != tokens["inferred"])
        try LoweringPhase().run(ctx)
        try CodegenPhase().run(ctx)
        let llvm = try String(contentsOfFile: try #require(ctx.generatedLLVMIRPath), encoding: .utf8)
        #expect(llvm.split(separator: "\n").contains { $0.contains("call ") && $0.contains("@kk_cpointer_reinterpret(") })
    }

    @Test(arguments: [false, true])
    func typedCallableReferenceRetainsReifiedPointee(bundled: Bool) throws {
        let path = "/virtual/cpointer-reinterpret-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        if bundled { try addFixture(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.LongVar
            fun reference(p: CPointer<IntVar>): () -> CPointer<LongVar> = p::reinterpret
            """.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let ast = try #require(ctx.ast)
        let ref = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .callableRef(_, member, _) = expr,
                  ctx.interner.resolve(member) == "reinterpret" else { return nil }
            let id = ExprID(rawValue: Int32(index))
            return sema.bindings.callableReferenceBinding(for: id) != nil ? id : nil
        }.first)
        let binding = try #require(sema.bindings.callableReferenceBinding(for: ref))
        let chosen = binding.chosenCallee
        #expect(sema.symbols.externalLinkName(for: chosen) == "kk_cpointer_reinterpret")
        #expect(sema.symbols.functionSignature(for: chosen)?.reifiedTypeParameterIndices == [1])
        try #require(binding.substitutedTypeArguments.count == 2)
        let pointee = try #require(ctx.symbol("kotlinx.cinterop.LongVar"))
        let pointeeType = sema.types.make(.classType(ClassType(classSymbol: pointee, args: [], nullability: .nonNull)))
        #expect(binding.substitutedTypeArguments[1] == pointeeType)
        let token = RuntimeTypeCheckToken.encode(type: pointeeType, sema: sema, interner: ctx.interner)
        #expect(token != 0)
        let reference = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == "reference" })
        #expect(reference.body.contains {
            if case let .constValue(_, .intLiteral(value)) = $0 { return value == token }
            return false
        })
        #expect(findAllKIRFunctions(in: module).contains { function in
            ctx.interner.resolve(function.name).hasPrefix("kk_reified_ref_thunk_") && function.body.contains {
                guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                return symbol == chosen && args.count == 2
            }
        })
    }

    @Test(arguments: [false, true])
    func rejectsNonPointedReifiedArgument(bundled: Bool) throws {
        let path = "/virtual/cpointer-reinterpret-invalid.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        if bundled { try addFixture(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            fun invalid(p: CPointer<IntVar>) = p.reinterpret<String>()
            """.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-BOUND" })
    }
}
