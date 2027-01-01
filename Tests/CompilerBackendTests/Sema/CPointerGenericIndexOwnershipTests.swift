@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerGenericIndexOwnershipTests {
    enum Mode: String, CaseIterable, Sendable {
        case bare, fullSource, partialSource, fullArtifact, partialArtifact, legacyArtifact
        var importsArtifact: Bool {
            self == .fullArtifact || self == .partialArtifact || self == .legacyArtifact
        }
        var loadsSource: Bool { self != .bare && self != .legacyArtifact }
        var isPartial: Bool { self == .partialSource || self == .partialArtifact }
    }

    private func addFixtures(to ctx: CompilationContext, mode: Mode) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotation = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = ctx.sourceManager.addFile(path: annotation.path, contents: annotation.contents, origin: .bundledStdlib)
        guard mode.loadsSource else { return }
        let authored = try #require(sources.first { $0.path.hasSuffix("/cinterop/CPointerElements.kt") })
        var contents = authored.contents
        if mode.isPartial {
            // A valid narrower linked overload is not the entire CPointed
            // surface. The old Int bootstrap must not disappear merely
            // because a linked callable has the same erased receiver shape.
            var text = try #require(String(data: contents, encoding: .utf8))
            let full = "<T : CPointed> CPointer<T>.get(index: Int): T"
            try #require(text.components(separatedBy: full).count == 2)
            text = text.replacingOccurrences(of: full, with: "<T : CVariable> CPointer<T>.get(index: Int): T")
            contents = Data(text.utf8)
        }
        _ = ctx.sourceManager.addFile(path: authored.path, contents: contents, origin: .bundledStdlib)
    }

    private func makeLibraryIfNeeded(in directory: URL, mode: Mode) throws -> String? {
        guard mode.importsArtifact else { return nil }
        let library = directory.appendingPathComponent("PointerIndices.kklib")
        let producer = makeCompilationContext(
            inputs: [], moduleName: "PointerIndices", emit: .library,
            outputPath: library.path, includeStdlib: false, stdlibOnly: true
        )
        try addFixtures(to: producer, mode: mode)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        return library.path
    }

    @Test(arguments: [Mode.bare, .fullSource, .fullArtifact])
    func pointerReadRequiresTheOperatorImportEvenWhenAnAliasIsVisible(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try makeLibraryIfNeeded(in: directory, mode: mode)
        let ctx = try semaContext(from: [
            """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package consumer
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.get as readElement

            fun alias(pointer: CPointer<IntVar>): IntVar = pointer.readElement(0)
            fun noOperator(pointer: CPointer<IntVar>): IntVar = pointer[0]
            fun noDirect(pointer: CPointer<IntVar>): IntVar = pointer.get(0)
            """,
            """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package consumer
            import kotlinx.cinterop.*

            fun wrongIndex(pointer: CPointer<IntVar>): IntVar = pointer["x"]
            fun wrongArgument(pointer: CPointer<IntVar>): IntVar = pointer.get(0.3)
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "get", count: 2),
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload"),
            .error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch"),
        ], bundledStdlibFiles: mode == .fullSource
            ? ["kotlin/internal/Annotations.kt", "kotlinx/cinterop/CPointerElements.kt"] : [],
            stdlibLibraryPath: library)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return name == ctx.interner.intern("readElement")
        })
        let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.externalLinkName(for: selected) == "kk_cpointer_get")
        #expect(sema.symbols.functionSignature(for: selected)?.parameterTypes == [sema.types.intType])
        #expect(sema.symbols.symbol(selected)?.flags.contains(.importedLibrary) == mode.importsArtifact)
    }

    @Test(arguments: Mode.allCases, [false, true])
    func narrowerIntSourceDoesNotClaimWideGenericIndex(mode: Mode, singleImport: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try makeLibraryIfNeeded(in: directory, mode: mode)
        let path = "/virtual/wide-pointer-indices.kt"
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false,
            stdlibLibraryPath: library
        )
        let imports = singleImport ? """
            import kotlinx.cinterop.CPointed
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.get
            """ : "import kotlinx.cinterop.*"
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            \(imports)
            import kotlinx.cinterop.get as readElement
            fun <T : CPointed> broadInt(pointer: CPointer<T>, index: Int): T = pointer[index]
            fun <T : CPointed> broadIntDirect(pointer: CPointer<T>, index: Int): T = pointer.get(index)
            fun <T : CPointed> broadAlias(pointer: CPointer<T>, index: Int): T = pointer.readElement(index)
            fun <T : CPointed> broadLong(pointer: CPointer<T>, index: Long): T = pointer.get(index)
            fun <T : CPointed> broadLongIndex(pointer: CPointer<T>, index: Long): T = pointer[index]
            fun narrowInt(pointer: CPointer<IntVar>, index: Int): IntVar = pointer.get(index)
            """.utf8))
        if !mode.importsArtifact { try addFixtures(to: ctx, mode: mode) }
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let variable = try #require(ctx.symbol("kotlinx.cinterop.CVariable"))
        let pointedType = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let variableType = sema.types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
        let get = ctx.interner.intern("get")
        let fqName = ["kotlinx", "cinterop", "get"].map(ctx.interner.intern)
        let candidates = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.externalLinkName(for: $0) == "kk_cpointer_get"
        }
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        for candidate in candidates {
            #expect(sema.symbols.parentSymbol(for: candidate) != pointer)
        }
        let allSignatures = candidates.compactMap { id in
            sema.symbols.functionSignature(for: id).map { (id, $0) }
        }
        let wideInt = allSignatures.filter { $0.1.parameterTypes == [sema.types.intType] && $0.1.typeParameterUpperBoundsList == [[pointedType]] }
        let wideLong = allSignatures.filter { $0.1.parameterTypes == [sema.types.longType] && $0.1.typeParameterUpperBoundsList == [[pointedType]] }
        let narrow = allSignatures.filter { $0.1.parameterTypes == [sema.types.intType] && $0.1.typeParameterUpperBoundsList == [[variableType]] }
        #expect(wideInt.count == 1, "The generic CPointed Int index survives a narrower source row")
        #expect(wideLong.count == 1)
        #expect(narrow.count == (mode.isPartial ? 1 : 0))
        #expect(candidates.count == (mode.isPartial ? 3 : 2))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer") && $0.message.contains("'get'")
        })
        func body(_ name: String) throws -> ExprID {
            try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                guard case let .funDecl(function) = ast.arena.decl(decl),
                      ctx.interner.resolve(function.name) == name,
                      case let .expr(expr, _) = function.body else { return nil }
                return expr
            }.first)
        }
        let indexed = try body("broadInt")
        let broadDeclaration = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).first { decl in
            guard case let .funDecl(function) = ast.arena.decl(decl) else { return false }
            return ctx.interner.resolve(function.name) == "broadInt"
        })
        let broadSymbol = try #require(sema.bindings.declSymbols[broadDeclaration])
        let broadSignature = try #require(sema.symbols.functionSignature(for: broadSymbol))
        let broadParameter = try #require(broadSignature.typeParameterSymbols.first)
        let broadT = sema.types.make(.typeParam(TypeParamType(symbol: broadParameter, nullability: .nonNull)))
        #expect(sema.types.declaredUpperBounds(for: broadParameter) == [pointedType])
        #expect(!sema.types.isSubtype(broadT, variableType))
        #expect(sema.bindings.callBinding(for: indexed)?.substitutedTypeArguments == [broadT])
        let wideIntID = try #require(wideInt.first?.0)
        #expect(sema.bindings.callBinding(for: indexed)?.chosenCallee == wideIntID,
                "Generic CPointed indexing must bind the wide candidate, not the narrower CVariable overload")
        for name in ["broadIntDirect", "broadAlias"] {
            let expr = try body(name)
            #expect(sema.bindings.callBinding(for: expr)?.chosenCallee == wideIntID)
        }
        let wideLongID = try #require(wideLong.first?.0)
        for name in ["broadLong", "broadLongIndex"] {
            let expr = try body(name)
            #expect(sema.bindings.callBinding(for: expr)?.chosenCallee == wideLongID)
        }
        let directNarrow = try body("narrowInt")
        #expect(sema.bindings.callBinding(for: directNarrow)?.chosenCallee == (narrow.first?.0 ?? wideIntID))
        // The narrower function is an actual source/import declaration,
        // not a synthetic impostor; retain it and its own binder.
        if let narrowID = narrow.first?.0 {
            // Probe the exact same post-checker caller type and candidates
            // without scope/tier filtering or the ordinary memo cache. This
            // distinguishes candidate applicability from collection order.
            guard case let .indexedAccess(receiver, indices, range) = ast.arena.expr(indexed) else {
                Issue.record("Expected indexed access")
                return
            }
            let actualReceiver = try #require(sema.bindings.exprType(for: receiver))
            let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
            let expectedReceiver = sema.types.make(.classType(ClassType(
                classSymbol: pointer, args: [.invariant(broadT)], nullability: .nonNull
            )))
            #expect(actualReceiver == expectedReceiver)
            let fileScopes = TypeCheckScopeBuilder().buildFileScopes(
                ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager
            )
            let scope = try #require(fileScopes[range.start.file.rawValue])
            let inference = TypeInferenceContext(
                ast: ast, sema: sema, resolver: OverloadResolver(), dataFlow: DataFlowAnalyzer(),
                interner: ctx.interner, scope: scope,
                implicitReceiverType: nil, loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
                flowState: DataFlowState(), currentFileID: range.start.file, enclosingClassSymbol: nil,
                visibilityChecker: VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: ctx.interner),
                outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false, useUnrestrictedBuilderInference: false,
                useProperTypeInferenceConstraintsProcessing: false, globalOptInMarkerNames: []
            )
            #expect(scope.lookupMergingChain(get).contains(wideIntID))
            #expect(scope.lookupMergingChain(ctx.interner.intern("readElement")).contains(wideIntID))
            #expect(!inference.isImportedSymbolShadowedBySource(wideIntID))
            #expect(!inference.isImportedSymbolShadowedBySource(narrowID))
            #expect(areDistinctLinkedGenericExtensionOverloads(fallback: wideIntID, ordinary: narrowID, symbols: sema.symbols, types: sema.types, sourceManager: ctx.sourceManager))
            let indexExpr = try #require(indices.first)
            let indexType = try #require(sema.bindings.exprType(for: indexExpr))
            #expect(indexType == sema.types.intType)
            let call = CallExpr(range: range, calleeName: get, args: [CallArg(type: indexType)], isOperatorCall: true)
            for expectedType in [nil, broadT] as [TypeID?] {
                let fresh = OverloadResolver().probeCall(
                    candidates: [narrowID, wideIntID], call: call, expectedType: expectedType,
                    implicitReceiverType: actualReceiver, ctx: sema
                )
                #expect(fresh.viableCandidates.map(\.symbol) == [wideIntID],
                        "Fresh probe expectedType=\(String(describing: expectedType)); diagnostics=\(fresh.failureDiagnostics)")
            }
            guard case let .memberCall(narrowReceiverExpr, _, _, narrowArgs, narrowRange) = ast.arena.expr(directNarrow) else {
                Issue.record("Expected direct narrow call")
                return
            }
            let narrowReceiver = try #require(sema.bindings.exprType(for: narrowReceiverExpr))
            let narrowResult = try #require(sema.bindings.exprType(for: directNarrow))
            let narrowArg = try #require(narrowArgs.first)
            let narrowArgType = try #require(sema.bindings.exprType(for: narrowArg.expr))
            #expect(sema.types.isSubtype(narrowResult, variableType))
            let narrowCall = CallExpr(range: narrowRange, calleeName: get, args: [CallArg(type: narrowArgType)])
            let freshNarrowResolver = OverloadResolver()
            let narrowProbe = freshNarrowResolver.probeCall(
                candidates: [narrowID, wideIntID], call: narrowCall, expectedType: narrowResult,
                implicitReceiverType: narrowReceiver, ctx: sema
            )
            let shapeSummary = [narrowID, wideIntID].compactMap { id -> String? in
                guard let sig = sema.symbols.functionSignature(for: id), let info = sema.symbols.symbol(id) else { return nil }
                return "id=\(id.rawValue), flags=\(info.flags.rawValue), owner=\(String(describing: sema.symbols.parentSymbol(for: id))), classBinders=\(sig.classTypeParameterCount), binders=\(sig.typeParameterSymbols), receiver=\(String(describing: sig.receiverType)), result=\(sig.returnType), bounds=\(sig.typeParameterUpperBoundsList)"
            }.joined(separator: "; ")
            #expect(narrowProbe.viableCandidates.map(\.symbol).contains(narrowID), "\(shapeSummary); failures=\(narrowProbe.failureDiagnostics)")
            let narrowed = freshNarrowResolver.resolveCall(
                candidates: [narrowID, wideIntID], call: narrowCall, expectedType: narrowResult,
                implicitReceiverType: narrowReceiver, ctx: sema
            )
            #expect(narrowed.chosenCallee == narrowID, "\(shapeSummary); viable=\(narrowProbe.viableCandidates.map(\.symbol))")
            #expect(sema.symbols.isSourceBackedSymbol(narrowID))
            #expect(!sema.symbols.isSyntheticStubSymbol(narrowID))
            #expect(sema.symbols.symbol(narrowID)?.flags.contains(.operatorFunction) == true)
        }
    }
}

extension CPointerGenericIndexOwnershipTests {
    @Test
    func ordinaryGenericReceiverBoundsChooseNarrowOnlyWhenProven() throws {
        let path = "/virtual/ordinary-bounded-index.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            open class Pointed
            open class Variable : Pointed()
            class Ptr<T : Pointed>
            operator fun <T : Pointed> Ptr<T>.get(index: Int): String = "wide"
            operator fun <T : Variable> Ptr<T>.get(index: Int): String = "narrow"
            fun <T : Pointed> broadIndex(pointer: Ptr<T>): String = pointer[0]
            fun <T : Pointed> broadDirect(pointer: Ptr<T>): String = pointer.get(0)
            fun <T : Variable> narrowIndex(pointer: Ptr<T>): String = pointer[0]
            fun <T : Variable> narrowDirect(pointer: Ptr<T>): String = pointer.get(0)
            """.utf8))
        try runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let pointer = try #require(ctx.symbol("Ptr"))
        let extensions = sema.symbols.lookupAll(fqName: [ctx.interner.intern("get")])
        #expect(extensions.count == 2)
        #expect(extensions.allSatisfy { sema.symbols.parentSymbol(for: $0) != pointer })
        let pointed = try #require(ctx.symbol("Pointed"))
        let variable = try #require(ctx.symbol("Variable"))
        let pointedType = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let variableType = sema.types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
        #expect(!sema.types.isSubtype(pointedType, variableType))
        #expect(sema.types.isSubtype(variableType, pointedType))
        let expected = ["broadIndex": pointedType, "broadDirect": pointedType,
                        "narrowIndex": variableType, "narrowDirect": variableType]
        var checked = 0
        for declaration in ast.sortedFiles.flatMap(\.topLevelDecls) {
            guard case let .funDecl(function) = ast.arena.decl(declaration),
                  let expectedBound = expected[ctx.interner.resolve(function.name)],
                  case let .expr(body, _) = function.body else { continue }
            let caller = try #require(sema.bindings.declSymbols[declaration])
            let callerSignature = try #require(sema.symbols.functionSignature(for: caller))
            let parameter = try #require(callerSignature.typeParameterSymbols.first)
            let callerT = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            #expect(sema.types.declaredUpperBounds(for: parameter) == [expectedBound])
            #expect(sema.types.isSubtype(callerT, variableType) == (expectedBound == variableType))
            let binding = try #require(sema.bindings.callBinding(for: body))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.typeParameterUpperBoundsList == [[expectedBound]], "Wrong selected bound for \(ctx.interner.resolve(function.name))")
            checked += 1
        }
        #expect(checked == 4)
    }
}

extension CPointerGenericIndexOwnershipTests {
    @Test
    func alphaRenamedTrueLinkedTwinRemainsShadowedAndDiagnosed() throws {
        let path = "/virtual/true-pointer-twin.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun <T : CPointed> probe(pointer: CPointer<T>, index: Int): T = pointer[index]
            """.utf8))
        try addFixtures(to: ctx, mode: .fullSource)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let get = ctx.interner.intern("get")
        let fqName = ["kotlinx", "cinterop", "get"].map(ctx.interner.intern)
        let source = try #require(sema.symbols.lookupAll(fqName: fqName).first { id in
            sema.symbols.isSourceBackedSymbol(id)
                && sema.symbols.externalLinkName(for: id) == "kk_cpointer_get"
                && sema.symbols.functionSignature(for: id)?.parameterTypes == [sema.types.intType]
        })
        let signature = try #require(sema.symbols.functionSignature(for: source))
        let binder = sema.symbols.define(
            kind: .typeParameter, name: ctx.interner.intern("Fresh"),
            fqName: fqName + [ctx.interner.intern("$testTwin"), ctx.interner.intern("Fresh")],
            declSite: nil, visibility: .private, flags: [.synthetic]
        )
        func aligned(_ type: TypeID) -> TypeID {
            alphaAlignedMethodType(type, sourceParameters: signature.typeParameterSymbols,
                                   targetParameters: [binder], types: sema.types)
        }
        let bounds = signature.typeParameterUpperBoundsList.map { $0.map(aligned) }
        sema.symbols.setTypeParameterUpperBounds(try #require(bounds.first), for: binder)
        // A deliberate semantic duplicate with a fresh binder, actual linked
        // signature and owner. It must not become a second visible overload.
        let twin = sema.symbols.define(
            kind: .function, name: get, fqName: fqName,
            declSite: nil, visibility: .public, flags: [.synthetic, .operatorFunction]
        )
        try #require(twin != source)
        // Actual source top-level extensions may have no explicit parent;
        // the bootstrap owns the package by FQName.
        let package = sema.symbols.lookup(fqName: Array(fqName.dropLast()))
        let owner = try #require(package)
        sema.symbols.setParentSymbol(owner, for: twin)
        sema.symbols.setFunctionSignature(FunctionSignature(
            receiverType: signature.receiverType.map(aligned), parameterTypes: signature.parameterTypes.map(aligned),
            returnType: aligned(signature.returnType), canThrow: signature.canThrow,
            valueParameterHasDefaultValues: signature.valueParameterHasDefaultValues,
            valueParameterIsVararg: signature.valueParameterIsVararg,
            typeParameterSymbols: [binder], typeParameterUpperBoundsList: bounds
        ), for: twin)
        sema.symbols.setExternalLinkName("kk_cpointer_get", for: twin)
        #expect(!areDistinctLinkedGenericExtensionOverloads(fallback: twin, ordinary: source, symbols: sema.symbols, types: sema.types, sourceManager: ctx.sourceManager))
        #expect(!hasOnlyDistinctLinkedGenericExtensionOverloads(twin, symbols: sema.symbols, types: sema.types, sourceManager: ctx.sourceManager))
        let file = try #require(ast.sortedFiles.first { ctx.sourceManager.path(of: $0.fileID) == path })
        let scopes = TypeCheckScopeBuilder().buildFileScopes(ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager)
        let scope = try #require(scopes[file.fileID.rawValue])
        let inference = TypeInferenceContext(
            ast: ast, sema: sema, resolver: OverloadResolver(), dataFlow: DataFlowAnalyzer(),
            interner: ctx.interner, scope: scope,
            implicitReceiverType: nil, loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
            flowState: DataFlowState(), currentFileID: file.fileID, enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: ctx.interner),
            outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false, useUnrestrictedBuilderInference: false,
            useProperTypeInferenceConstraintsProcessing: false, globalOptInMarkerNames: []
        )
        #expect(inference.isImportedSymbolShadowedBySource(twin))
        #expect(!scope.lookupMergingChain(get).contains(twin))
        let diagnostics = DiagnosticEngine()
        sema.bundledIndex.warnSyntheticOverlaps(
            symbols: sema.symbols, types: sema.types, diagnostics: diagnostics,
            interner: ctx.interner, sourceManager: ctx.sourceManager
        )
        #expect(diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer") && $0.message.contains("'get'")
        })
    }
}

extension CPointerGenericIndexOwnershipTests {
    @Test(arguments: ["plain", "suppressed", "unlinked"])
    func userExtensionCannotClaimLinkedFallbackDistinction(mode: String) throws {
        let path = "/virtual/user-pointer-index.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let userDeclaration: String
        switch mode {
        case "plain":
            userDeclaration = """
            @KsSymbolName("kk_cpointer_get")
            external operator fun <T : CVariable> CPointer<T>.get(index: Int): T
            """
        case "suppressed":
            userDeclaration = """
            @Suppress("KSWIFTK-SEMA-0007", "KSWIFTK-SEMA-0008")
            @KsSymbolName("kk_cpointer_get")
            external operator fun <T : CVariable> CPointer<T>.get(index: Int): T
            """
        default:
            userDeclaration = "operator fun <T : CVariable> CPointer<T>.get(index: Int): T = pointed"
        }
        let userFile = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop
            import kotlin.internal.KsSymbolName
            \(userDeclaration)
            """.utf8))
        try addFixtures(to: ctx, mode: .bare)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "get"].map(ctx.interner.intern)
        let all = sema.symbols.lookupAll(fqName: fqName)
        let ordinary = try #require(all.first { sema.symbols.symbol($0)?.declSite?.start.file == userFile })
        let pointed = try #require(ctx.symbol("kotlinx.cinterop.CPointed"))
        let pointedType = sema.types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let fallback = try #require(all.first {
            sema.symbols.isSyntheticStubSymbol($0)
                && sema.symbols.externalLinkName(for: $0) == "kk_cpointer_get"
                && sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.intType]
                && sema.symbols.functionSignature(for: $0)?.typeParameterUpperBoundsList == [[pointedType]]
        })
        #expect(ctx.sourceManager.origin(of: userFile) == .user)
        #expect(sema.symbols.isSourceBackedSymbol(ordinary))
        #expect(sema.symbols.externalLinkName(for: ordinary) == (mode == "unlinked" ? nil : "kk_cpointer_get"))
        if mode != "unlinked" {
            for code in ["KSWIFTK-SEMA-0007", "KSWIFTK-SEMA-0008"] {
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == code })
            }
        }
        #expect(!areDistinctLinkedGenericExtensionOverloads(fallback: fallback, ordinary: ordinary, symbols: sema.symbols, types: sema.types, sourceManager: ctx.sourceManager),
                "An untrusted source symbol cannot claim stdlib fallback distinction; diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
