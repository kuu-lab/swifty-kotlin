@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CPointerReinterpretSourceOwnershipTests {
    enum Mode: CaseIterable {
        case bare, source, artifact, legacyArtifact, memberArtifact

        var imported: Bool {
            self == .artifact || self == .legacyArtifact || self == .memberArtifact
        }
    }

    @Test(arguments: ["reinterpret", "toCPointer"], [0, 1, 2, 3])
    func missingConversionKeepsOccupiedBinders(name: String, occupied: Int) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: interner)
        func nominal(_ name: String) -> SymbolID {
            phase.ensureClassSymbol(named: name, in: pkg, symbols: symbols, interner: interner)
        }
        let pointer = nominal("CPointer")
        let pointed = types.make(.classType(ClassType(classSymbol: nominal("CPointed"))))
        let variable = types.make(.classType(ClassType(classSymbol: nominal("CVariable"))))
        let functionName = interner.intern(name)
        let fqName = pkg + [functionName]
        let t = interner.intern("T")
        let value = name == "toCPointer"
        let link = value ? "kk_long_to_cpointer" : "kk_cpointer_reinterpret"
        let receiver = value ? types.longType : types.make(.classType(ClassType(classSymbol: pointer, args: [.star])))
        func result(_ binder: SymbolID) -> TypeID {
            let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            return types.make(.classType(ClassType(classSymbol: pointer,
                args: [.invariant(element)], nullability: value ? .nullable : .nonNull)))
        }
        let spellings = [fqName + [t], fqName + [interner.intern("$compat"), t],
                         fqName + [interner.intern("$compat0"), t], fqName + [interner.intern("$compat1"), t]]
        var ordinary: (owner: SymbolID, binder: SymbolID, signature: FunctionSignature)?
        var reserved: [SymbolID] = []
        for index in 0 ..< occupied {
            let binder = symbols.define(kind: .typeParameter, name: t, fqName: spellings[index],
                                        declSite: nil, visibility: .private)
            symbols.setTypeParameterUpperBounds([variable], for: binder)
            if index == 0 {
                let owner = symbols.define(kind: .function, name: functionName, fqName: fqName,
                                           declSite: nil, visibility: .public)
                symbols.setParentSymbol(owner, for: binder)
                let ordinaryReceiver = value ? types.intType : types.make(.classType(ClassType(
                    classSymbol: pointer, args: [.invariant(variable)])))
                let signature = FunctionSignature(receiverType: ordinaryReceiver, parameterTypes: [],
                    returnType: result(binder), typeParameterSymbols: [binder],
                    typeParameterUpperBoundsList: [[variable]])
                symbols.setFunctionSignature(signature, for: owner)
                symbols.setExternalLinkName(link, for: owner)
                ordinary = (owner, binder, signature)
            } else {
                reserved.append(binder)
            }
        }
        let sourceManager = SourceManager()
        var previous: (function: SymbolID, binder: SymbolID, count: Int)?
        for _ in 0 ..< 2 {
            phase.registerMissingCInteropPointerConversionFallbacks(symbols: symbols, types: types,
                interner: interner, sourceManager: sourceManager)
            let candidates = symbols.lookupAll(fqName: fqName)
            #expect(candidates.count == (occupied == 0 ? 1 : 2))
            if let ordinary {
                #expect(symbols.parentSymbol(for: ordinary.binder) == ordinary.owner)
                #expect(symbols.typeParameterUpperBounds(for: ordinary.binder) == [variable])
                #expect(symbols.symbol(ordinary.binder)?.flags.contains(.synthetic) == false)
                #expect(symbols.functionSignature(for: ordinary.owner) == ordinary.signature)
                #expect(symbols.externalLinkName(for: ordinary.owner) == link)
            }
            for binder in reserved {
                #expect(symbols.parentSymbol(for: binder) == nil)
                #expect(symbols.typeParameterUpperBounds(for: binder) == [variable])
                #expect(symbols.symbol(binder)?.flags.contains(.synthetic) == false)
            }
            let fallback = try #require(candidates.first {
                symbols.isSyntheticStubSymbol($0) && symbols.externalLinkName(for: $0) == link
            })
            let signature = try #require(symbols.functionSignature(for: fallback))
            let binder = try #require(signature.typeParameterSymbols.first)
            #expect(symbols.parentSymbol(for: binder) == fallback)
            #expect(symbols.typeParameterUpperBounds(for: binder) == [pointed])
            #expect(symbols.symbol(binder)?.fqName == spellings[occupied])
            #expect(signature.typeParameterUpperBoundsList == [[pointed]])
            #expect(signature.receiverType == receiver)
            #expect(signature.returnType == result(binder))
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.reifiedTypeParameterIndices.isEmpty)
            #expect(symbols.symbol(fallback)?.flags.contains(value ? .inlineFunction : .requiresLexicalExtensionScope) == true)
            if let previous {
                #expect(previous.function == fallback)
                #expect(previous.binder == binder)
                #expect(previous.count == symbols.count)
            }
            previous = (fallback, binder, symbols.count)
        }
    }

    private let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.CPointed
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.LongVar
        import kotlinx.cinterop.reinterpret
        import kotlinx.cinterop.reinterpret as viewAs
        typealias LongAlias = LongVar
        fun cast(p: CPointer<IntVar>): CPointer<LongVar> = p.reinterpret<LongVar>()
        fun alias(p: CPointer<IntVar>): CPointer<LongAlias> = p.viewAs<LongAlias>()
        fun inferred(p: CPointer<LongVar>): CPointer<IntVar> = p.reinterpret()
        fun safe(p: CPointer<IntVar>?): CPointer<LongVar>? = p?.reinterpret<LongVar>()
        fun CPointer<IntVar>.implicitCast(): CPointer<LongVar> = reinterpret<LongVar>()
        inline fun <reified R : CPointed> forward(p: CPointer<IntVar>): CPointer<R> = p.reinterpret<R>()
        """

    private func addFixture(to ctx: CompilationContext, mode: Mode = .source) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/CPointer.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            var contents = source.contents
            if (mode == .legacyArtifact || mode == .memberArtifact) && suffix.hasSuffix("/CPointer.kt") {
                let current = try #require(String(data: contents, encoding: .utf8))
                let currentTail = """
                }

                @KsSymbolName("kk_cpointer_reinterpret")
                public external fun <T : CPointed> CPointer<*>.reinterpret(): CPointer<T>
                """
                let oldTail = """

                    @KsSymbolName("kk_cpointer_reinterpret")
                    public external inline fun <reified R : CPointed> reinterpret(): CPointer<R>
                }
                """
                try #require(current.contains(currentTail))
                let replacement = mode == .memberArtifact ? oldTail : "}"
                contents = Data(current.replacingOccurrences(of: currentTail, with: replacement).utf8)
            }
            _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: Mode.allCases)
    func reinterpretHasExactOrdinaryOwnerAndToken(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Reinterpret.kklib")
        if mode.imported {
            let producer = makeCompilationContext(
                inputs: [], moduleName: "Reinterpret", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true
            )
            try addFixture(to: producer, mode: mode)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            let producerSema = try #require(producer.sema)
            let name = ["kotlinx", "cinterop", "reinterpret"].map(producer.interner.intern)
            let linked = producerSema.symbols.lookupAll(fqName: name).filter {
                producerSema.symbols.externalLinkName(for: $0) == "kk_cpointer_reinterpret"
            }
            try #require(linked.count == 1)
            let linkedID = try #require(linked.first)
            let declaration = try #require(producerSema.symbols.symbol(linkedID))
            #expect((declaration.declSite != nil) == (mode == .artifact))
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(
                with: Data(contentsOf: library.appendingPathComponent("manifest.json"))
            ) as? [String: Any])
            let metadataPath = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadataPath)))
            let members = records.filter { $0.fqName == "kotlinx.cinterop.CPointer.reinterpret" && $0.kind == .function }
            let extensions = records.filter { $0.fqName == "kotlinx.cinterop.reinterpret" && $0.kind == .function }
            #expect(members.count == (mode == .memberArtifact ? 1 : 0))
            #expect(extensions.count == (mode == .artifact ? 1 : 0))
            if mode != .legacyArtifact {
                let record = try #require((mode == .artifact ? extensions : members).first)
                #expect((record.externalLinkName ?? record.mangledName) == "kk_cpointer_reinterpret")
                #expect(record.arity == 0)
                #expect(!record.isInline)
                #expect(record.callableBodyOrigin == .noSourceBody)
                #expect(record.callableTypeParameterSignatures.count == (mode == .artifact ? 1 : 2))
                #expect(record.reifiedTypeParameterIndices == (mode == .artifact ? [] : [1]))
                #expect(!record.canThrow)
            }
        }
        let path = "/virtual/cpointer-reinterpret.kt"
        let wildcard = "/virtual/cpointer-wildcard.kt"
        let user = "/virtual/cpointer-user.kt"
        let ctx = makeCompilationContext(
            inputs: [path, wildcard, user], emit: .llvmIR, outputPath: directory.appendingPathComponent("Consumer.ll").path,
            includeStdlib: false, stdlibLibraryPath: mode.imported ? library.path : nil,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
        _ = ctx.sourceManager.addFile(path: wildcard, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package wildcard
            import kotlinx.cinterop.*
            fun wildcardCast(p: CPointer<*>): CPointer<LongVar> = p.reinterpret()
            """.utf8))
        _ = ctx.sourceManager.addFile(path: user, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package custom
            import kotlinx.cinterop.*
            fun CPointer<IntVar>.reinterpret(): Int = 17
            fun chooseLocal(p: CPointer<IntVar>): Int = p.reinterpret()
            """.utf8))
        if mode == .source { try addFixture(to: ctx) }
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let owner = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let bound = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let fqName = ["kotlinx", "cinterop", "reinterpret"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.symbol($0)?.kind == .function
        }
        #expect(declarations.count == 1)
        let chosen = try #require(declarations.first)
        let declaration = try #require(sema.symbols.symbol(chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(sema.symbols.parentSymbol(for: chosen) != owner)
        #expect(signature.receiverType == sema.types.make(.classType(ClassType(classSymbol: owner, args: [.star]))))
        #expect(sema.symbols.externalLinkName(for: chosen) == "kk_cpointer_reinterpret")
        #expect(signature.parameterTypes.isEmpty)
        try #require(signature.typeParameterSymbols.count == 1)
        #expect(signature.classTypeParameterCount == 0)
        #expect(signature.reifiedTypeParameterIndices.isEmpty)
        #expect(signature.typeParameterUpperBoundsList == [[bound]])
        let result = sema.types.make(.typeParam(TypeParamType(symbol: signature.typeParameterSymbols[0], nullability: .nonNull)))
        #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(result)]))))
        #expect(!signature.canThrow)
        #expect(!signature.isSuspend)
        if mode == .source {
            #expect(declaration.declSite != nil)
            #expect(!declaration.flags.contains(.synthetic))
        } else if mode != .artifact {
            #expect(declaration.declSite == nil)
            #expect(declaration.flags.contains(.synthetic))
            let isImported = sema.symbols.isImportedStdlibSymbol(chosen)
            #expect(!isImported)
        } else {
            let isImported = sema.symbols.isImportedStdlibSymbol(chosen)
            #expect(isImported)
        }

        let local = try #require(ctx.symbol("custom.reinterpret"))
        let chooseLocal = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == "chooseLocal" })
        #expect(chooseLocal.body.contains { instruction in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
            return symbol == local && arguments.count == 1
        })
        var tokens: [String: Int64] = [:]
        for name in ["cast", "alias", "inferred", "safe", "implicitCast", "forward", "wildcardCast"] {
            let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, arguments, _, throwing, _, _, _) = instruction,
                      (symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)) == "kk_cpointer_reinterpret"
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
        #expect(tokens["cast"] == tokens["wildcardCast"])
        #expect(tokens["cast"] == tokens["implicitCast"])
        #expect(tokens["cast"] != tokens["inferred"])
        try LoweringPhase().run(ctx)
        try CodegenPhase().run(ctx)
        let llvm = try String(contentsOfFile: try #require(ctx.generatedLLVMIRPath), encoding: .utf8)
        #expect(llvm.split(separator: "\n").contains { $0.contains("call ") && $0.contains("@kk_cpointer_reinterpret(") })

        let missing = makeCompilationContext(
            inputs: [path], includeStdlib: false, stdlibLibraryPath: mode.imported ? library.path : nil,
            allowDefaultStdlibLibrary: false
        )
        if mode == .source { try addFixture(to: missing) }
        _ = missing.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            fun missingImport(p: CPointer<IntVar>): CPointer<IntVar> = p.reinterpret<IntVar>()
            """.utf8))
        try runSema(missing)
        #expect(missing.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test(arguments: [false, true])
    func typedCallableReferenceRetainsConcretePointee(bundled: Bool) throws {
        let path = "/virtual/cpointer-reinterpret-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        if bundled { try addFixture(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.LongVar
            import kotlinx.cinterop.reinterpret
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
        #expect(sema.symbols.functionSignature(for: chosen)?.reifiedTypeParameterIndices.isEmpty == true)
        try #require(binding.substitutedTypeArguments.count == 1)
        let pointee = try #require(ctx.symbol("kotlinx.cinterop.LongVar"))
        let pointeeType = sema.types.make(.classType(ClassType(classSymbol: pointee, args: [], nullability: .nonNull)))
        #expect(binding.substitutedTypeArguments[0] == pointeeType)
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
    func rejectsNonPointedArgumentAndNullableReceiver(bundled: Bool) throws {
        let path = "/virtual/cpointer-reinterpret-invalid.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        if bundled { try addFixture(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.reinterpret
            fun invalid(p: CPointer<IntVar>) = p.reinterpret<String>()
            fun unsafe(p: CPointer<IntVar>?) = p.reinterpret<IntVar>()
            """.utf8))
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code).sorted() == ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-BOUND"])
    }

    @Test(arguments: [false, true])
    func nonReifiedTypeParameterRequiresAConcreteRuntimeToken(bundled: Bool) throws {
        let path = "/virtual/cpointer-reinterpret-erased.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        if bundled { try addFixture(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun <T : CPointed> erased(p: CPointer<*>): CPointer<T> = p.reinterpret<T>()
            """.utf8))
        try runSema(ctx)
        try #require(ctx.errorDiagnostics.isEmpty)
        try BuildKIRPhase().run(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-KIR-RESULT-TOKEN"])
    }
}
