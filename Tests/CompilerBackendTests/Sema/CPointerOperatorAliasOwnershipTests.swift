@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerOperatorAliasOwnershipTests {
    enum Mode: String, CaseIterable, Sendable {
        case bare, canonicalSource, aliasedSource, partialSource, canonicalArtifact, aliasedArtifact, partialArtifact, legacyArtifact
        var importsArtifact: Bool {
            self == .canonicalArtifact || self == .aliasedArtifact || self == .partialArtifact || self == .legacyArtifact
        }
        var authored: Bool { self != .bare && self != .legacyArtifact }
        var aliased: Bool { self == .aliasedSource || self == .aliasedArtifact || partial }
        var partial: Bool { self == .partialSource || self == .partialArtifact }
    }

    private struct Row {
        let nominal: String
        let value: String
        let linkSuffix: String
        let generic: Bool
        var element: String { nominal + (generic ? "<\(value)>" : "") }
    }

    private let rows: [Row] = [
        .init(nominal: "BooleanVarOf", value: "Boolean", linkSuffix: "bool", generic: true),
        .init(nominal: "ByteVarOf", value: "Byte", linkSuffix: "byte", generic: true),
        .init(nominal: "ShortVar", value: "Short", linkSuffix: "short", generic: false),
        .init(nominal: "IntVar", value: "Int", linkSuffix: "int", generic: false),
        .init(nominal: "LongVar", value: "Long", linkSuffix: "long", generic: false),
        .init(nominal: "UByteVar", value: "UByte", linkSuffix: "ubyte", generic: false),
        .init(nominal: "UShortVar", value: "UShort", linkSuffix: "ushort", generic: false),
        .init(nominal: "UIntVar", value: "UInt", linkSuffix: "uint", generic: false),
        .init(nominal: "ULongVar", value: "ULong", linkSuffix: "ulong", generic: false),
        .init(nominal: "FloatVar", value: "Float", linkSuffix: "float", generic: false),
        .init(nominal: "DoubleVar", value: "Double", linkSuffix: "double", generic: false),
    ]

    private func addFixtures(to ctx: CompilationContext, mode: Mode, missingNullableByteLong: Bool = false) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotations = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        guard mode.authored else { return }
        for name in ["CPointerPrimitiveArithmetic.kt", "CPointerPrimitiveSetters.kt"] {
            let file = try #require(sources.first { $0.path.hasSuffix("/cinterop/" + name) })
            var text = try #require(String(data: file.contents, encoding: .utf8))
            if mode.aliased {
                for (old, new) in [
                    ("kotlinx.cinterop.ByteVarOf<kotlin.Byte>", "ByteVar"),
                    ("kotlinx.cinterop.BooleanVarOf<kotlin.Boolean>", "BooleanVar"),
                    ("kotlinx.cinterop.IntVar", "NativeIntVar"),
                ] {
                    try #require(text.contains(old))
                    text = text.replacingOccurrences(of: old, with: new)
                }
                if name == "CPointerPrimitiveArithmetic.kt" {
                    text += "\npublic typealias NativeIntVar = IntVar\n"
                }
            }
            if mode.partial {
                let row = name == "CPointerPrimitiveArithmetic.kt" ? """
                    @kotlin.internal.KsSymbolName("kk_cpointer_plus")
                    public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?
                    """ : """
                    @kotlin.internal.KsSymbolName("kk_cpointer_set_uint")
                    public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>.set(index: kotlin.Long, value: kotlin.UInt): kotlin.Unit
                    """
                try #require(text.components(separatedBy: row).count == 2)
                text = text.replacingOccurrences(of: row, with: "")
            }
            if missingNullableByteLong, name == "CPointerPrimitiveArithmetic.kt" {
                let absent = """
                    @kotlin.internal.KsSymbolName("kk_cpointer_plus")
                    public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>?
                    """
                try #require(text.components(separatedBy: absent).count == 2)
                text = text.replacingOccurrences(of: absent, with: "")
            }
            _ = ctx.sourceManager.addFile(path: file.path, contents: Data(text.utf8), origin: .bundledStdlib)
        }
        try addAppleBytePointerOperatorFixture(to: ctx, sources: sources)
    }

    private func rowTypes(_ row: Row, index: String, in ctx: CompilationContext, sema: SemaModule) throws
        -> (nullable: TypeID, nonNull: TypeID, argument: TypeID, value: TypeID) {
        let types = sema.types
        let primitive: [String: TypeID] = [
            "Boolean": types.booleanType, "Byte": types.byteType, "Short": types.shortType,
            "Int": types.intType, "Long": types.longType, "UByte": types.ubyteType,
            "UShort": types.ushortType, "UInt": types.uintType, "ULong": types.ulongType,
            "Float": types.floatType, "Double": types.doubleType,
        ]
        let value = try #require(primitive[row.value])
        let element = try #require(ctx.symbol("kotlinx.cinterop." + row.nominal))
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let concrete = types.make(.classType(ClassType(classSymbol: element,
            args: row.generic ? [.invariant(value)] : [], nullability: .nonNull)))
        let receiver = types.make(.classType(ClassType(classSymbol: pointer,
            args: [.invariant(concrete)], nullability: .nonNull)))
        return (types.makeNullable(receiver), receiver, index == "Int" ? types.intType : types.longType, value)
    }

    @Test(arguments: Mode.allCases)
    func equivalentAliasedPointerOperatorsRetainExactRows(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerOperators.kklib")
        if mode.importsArtifact {
            let producer = makeCompilationContext(inputs: [], moduleName: "PointerOperators", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addFixtures(to: producer, mode: mode)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        var snippets = rows.flatMap { row in
            ["Int", "Long"].flatMap { index in
                let suffix = row.value + index
                return [
                    "fun plus\(suffix)(p: CPointer<\(row.element)>?, i: \(index)): CPointer<\(row.element)>? = p.shift(index = i)",
                    "fun operator\(suffix)(p: CPointer<\(row.element)>?, i: \(index)): CPointer<\(row.element)>? = p + i",
                    "fun set\(suffix)(p: CPointer<\(row.element)>, i: \(index), v: \(row.value)): Unit = p.write(index = i, value = v)",
                ]
            }
        }
        if mode.authored {
            snippets += [
                "fun appleByteViaAlias(p: CPointer<ByteVar>, i: Int): CPointer<ByteVar> = p.shift(index = i)",
                "fun appleUByteViaAlias(p: CPointer<UByteVar>, i: Long): CPointer<UByteVar> = p.shift(index = i)",
                "fun appleByteWithAliasImport(p: CPointer<ByteVar>, i: Int): CPointer<ByteVar> = p.plus(index = i)",
                "fun appleUByteWithAliasImport(p: CPointer<UByteVar>, i: Long): CPointer<UByteVar> = p.plus(index = i)",
            ]
        }
        let path = "/virtual/aliased-pointer-operators.kt"
        let applePath = "/virtual/apple-pointer-control.kt"
        let ctx = makeCompilationContext(inputs: mode.authored ? [path, applePath] : [path], includeStdlib: false,
            stdlibLibraryPath: mode.importsArtifact ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            import kotlinx.cinterop.plus as shift
            import kotlinx.cinterop.set as write
            \(snippets.joined(separator: "\n"))
            """.utf8))
        if mode.authored {
            _ = ctx.sourceManager.addFile(path: applePath, contents: Data("""
                @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
                import kotlinx.cinterop.*
                fun appleByte(p: CPointer<ByteVar>, i: Int): CPointer<ByteVar> = p.plus(index = i)
                fun appleUByte(p: CPointer<UByteVar>, i: Long): CPointer<UByteVar> = p.plus(index = i)
                """.utf8))
        }
        if !mode.importsArtifact { try addFixtures(to: ctx, mode: mode) }
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer")
                && ($0.message.contains("'plus'") || $0.message.contains("'set'"))
        }, "Distinct actual typed rows must not generate an overlap warning")
        func body(_ name: String) throws -> ExprID {
            try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
                guard case let .funDecl(function) = ast.arena.decl(decl),
                      ctx.interner.resolve(function.name) == name,
                      case let .expr(expr, _) = function.body else { return nil }
                return expr
            }.first)
        }
        let package = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        for row in rows {
            for index in ["Int", "Long"] {
                let parts = try rowTypes(row, index: index, in: ctx, sema: sema)
                let suffix = row.value + index
                for op in ["plus", "set"] {
                    let link = op == "plus" ? "kk_cpointer_plus" : "kk_cpointer_set_" + row.linkSuffix
                    let receiver = op == "plus" ? parts.nullable : parts.nonNull
                    let parameters = op == "plus" ? [parts.argument] : [parts.argument, parts.value]
                    let result = op == "plus" ? parts.nullable : sema.types.unitType
                    let all = sema.symbols.lookupAll(fqName: package + [ctx.interner.intern(op)]).filter {
                        guard sema.symbols.externalLinkName(for: $0) == link,
                              let signature = sema.symbols.functionSignature(for: $0) else { return false }
                        return signature.receiverType == receiver && signature.parameterTypes == parameters && signature.returnType == result
                    }
                    #expect(all.count == 1, "\(mode) \(op) \(suffix) must have one lexical declaration")
                    let authored = mode.authored && !(mode.partial && row.value == "UInt" && index == "Long")
                    let id = try #require(all.first { candidate in
                        if authored {
                            return sema.symbols.isSourceBackedSymbol(candidate) && !sema.symbols.isSyntheticStubSymbol(candidate)
                        }
                        return sema.symbols.isSyntheticStubSymbol(candidate) || sema.symbols.isImportedStdlibSymbol(candidate)
                    })
                    let signature = try #require(sema.symbols.functionSignature(for: id))
                    #expect(!signature.canThrow)
                    #expect(sema.symbols.symbol(id)?.flags.contains(.operatorFunction) == true)
                    let labels = op == "plus" ? ["index"] : ["index", "value"]
                    #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
                    for name in op == "plus" ? ["plus" + suffix, "operator" + suffix] : ["set" + suffix] {
                        let expr = try body(name)
                        if mode.partial && row.value == "UInt" && index == "Long" && op == "plus" {
                            let fileScopes = TypeCheckScopeBuilder().buildFileScopes(ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager)
                            let file = try #require(ast.sortedFiles.first { ctx.sourceManager.path(of: $0.fileID) == path })
                            let scope = try #require(fileScopes[file.fileID.rawValue])
                            let inference = TypeInferenceContext(
                                ast: ast, sema: sema, resolver: OverloadResolver(), dataFlow: DataFlowAnalyzer(),
                                interner: ctx.interner, scope: scope, implicitReceiverType: nil, loopDepth: 0,
                                loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
                                flowState: DataFlowState(), currentFileID: file.fileID, enclosingClassSymbol: nil,
                                visibilityChecker: VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: ctx.interner),
                                outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false,
                                useUnrestrictedBuilderInference: false, useProperTypeInferenceConstraintsProcessing: false,
                                globalOptInMarkerNames: []
                            )
                            let scoped = scope.lookupMergingChain(ctx.interner.intern("plus"))
                            let aliased = scope.lookupMergingChain(ctx.interner.intern("shift"))
                            #expect(scoped.contains(id), "Explicit wildcard must retain the missing exact fallback")
                            #expect(aliased.contains(id), "Explicit import alias must retain the missing exact fallback")
                            #expect(!inference.isImportedSymbolShadowedBySource(id))
                            let astRange = try #require(ast.arena.exprRange(expr))
                            let call = CallExpr(range: astRange, calleeName: ctx.interner.intern("plus"),
                                args: [CallArg(type: parts.argument)], isOperatorCall: true)
                            let peers = sema.symbols.lookupAll(fqName: package + [ctx.interner.intern("plus")])
                            let probe = OverloadResolver().probeCall(candidates: peers, call: call, expectedType: parts.nullable,
                                implicitReceiverType: parts.nullable, ctx: sema)
                            #expect(probe.viableCandidates.map(\.symbol) == [id], "Only the exact typed missing row is applicable")
                        }
                        let chosen = try #require(sema.bindings.callBinding(for: expr)?.chosenCallee)
                        let alias = name.hasPrefix("operator") && mode.authored && !mode.importsArtifact
                            && sema.symbols.symbol(chosen)?.flags.contains(.extensionMemberAlias) == true
                            && sema.symbols.externalLinkName(for: chosen) == link
                            && sema.symbols.functionSignature(for: chosen) == signature
                        #expect(chosen == id || alias, "Wrong exact typed operator identity: \(mode) \(name)")
                    }
                }
            }
        }
        if mode.authored {
            for name in ["appleByte", "appleUByte", "appleByteViaAlias", "appleUByteViaAlias",
                         "appleByteWithAliasImport", "appleUByteWithAliasImport"] {
                let expr = try body(name)
                let id = try #require(sema.bindings.callBinding(for: expr)?.chosenCallee)
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let receiver = try #require(signature.receiverType)
                #expect(sema.symbols.symbol(id)?.flags.contains(.extensionMemberAlias) == false)
                #expect(sema.types.makeNonNullable(receiver) == receiver, "\(mode) \(name)")
                #expect(signature.returnType == receiver)
                #expect(sema.symbols.externalLinkName(for: id) != "kk_cpointer_plus", "\(mode) \(name)")
            }
        }
    }
}

extension CPointerOperatorAliasOwnershipTests {
    @Test(arguments: [false, true])
    func wildcardOperatorAuthorityRejectsTrueTwinOrUntrustedPeer(untrustedPeer: Bool) throws {
        let path = "/virtual/concrete-pointer-wildcard-authority.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data((untrustedPeer ? """
            package kotlinx.cinterop
            class UntrustedPointer
            operator fun UntrustedPointer.plus(index: Int): UntrustedPointer = this
            """ : "fun ordinaryControl(): Int = 1").utf8))
        try addFixtures(to: ctx, mode: untrustedPeer ? .partialSource : .canonicalSource)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let row = try #require(rows.first { $0.value == "UInt" })
        let types = try rowTypes(row, index: "Long", in: ctx, sema: sema)
        let fqName = ["kotlinx", "cinterop", "plus"].map(ctx.interner.intern)
        let original = try #require(sema.symbols.lookupAll(fqName: fqName).first { id in
            guard sema.symbols.externalLinkName(for: id) == "kk_cpointer_plus",
                  let signature = sema.symbols.functionSignature(for: id) else { return false }
            return signature.receiverType == types.nullable && signature.parameterTypes == [types.argument]
        })
        let fallback: SymbolID
        if untrustedPeer {
            fallback = original
            try #require(sema.symbols.isSyntheticStubSymbol(fallback))
            let user = try #require(sema.symbols.lookupAll(fqName: fqName).first { id in
                sema.symbols.symbol(id)?.declSite.map { ctx.sourceManager.path(of: $0.start.file) == path } == true
            })
            #expect(sema.symbols.isSourceBackedSymbol(user))
            #expect(sema.symbols.externalLinkName(for: user) == nil)
        } else {
            try #require(sema.symbols.isSourceBackedSymbol(original))
            let signature = try #require(sema.symbols.functionSignature(for: original))
            fallback = sema.symbols.define(kind: .function, name: try #require(fqName.last), fqName: fqName,
                declSite: nil, visibility: .public, flags: [.synthetic, .operatorFunction])
            try #require(fallback != original)
            sema.symbols.setFunctionSignature(signature, for: fallback)
            sema.symbols.setExternalLinkName("kk_cpointer_plus", for: fallback)
        }
        #expect(!hasOnlyDistinctLinkedConcreteOperatorOverloads(fallback, symbols: sema.symbols,
            types: sema.types, sourceManager: ctx.sourceManager))
        let diagnostics = DiagnosticEngine()
        sema.bundledIndex.warnSyntheticOverlaps(symbols: sema.symbols, types: sema.types,
            diagnostics: diagnostics, interner: ctx.interner, sourceManager: ctx.sourceManager)
        let pointerWarnings = diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer")
                && ($0.message.contains("'plus'") || $0.message.contains("'set'"))
        }
        // The actual synthetic twin is a warning-worthy overlap; the
        // separate, unrelated project declaration must not create one.
        #expect(pointerWarnings.isEmpty == untrustedPeer, "\(pointerWarnings)")
    }

}


extension CPointerOperatorAliasOwnershipTests {
    @Test(arguments: [false, true])
    func missingNullableByteLongBesideAppleSpecialization(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("MissingPointerOperators.kklib")
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "MissingPointerOperators", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addFixtures(to: producer, mode: .canonicalArtifact, missingNullableByteLong: true)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/missing-nullable-byte-long.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            import kotlinx.cinterop.plus as shift
            fun missingByteDirect(p: CPointer<ByteVar>?, i: Long): CPointer<ByteVar>? = p.plus(index = i)
            fun missingByteAlias(p: CPointer<ByteVar>?, i: Long): CPointer<ByteVar>? = p.shift(index = i)
            fun missingByteOperator(p: CPointer<ByteVar>?, i: Long): CPointer<ByteVar>? = p + i
            fun appleNonNull(p: CPointer<ByteVar>, i: Long): CPointer<ByteVar> = p.plus(index = i)
            """.utf8))
        if !imported { try addFixtures(to: ctx, mode: .canonicalSource, missingNullableByteLong: true) }
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.CPointer")
                && $0.message.contains("'plus'")
        })
        let appleCall = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  ctx.interner.resolve(function.name) == "appleNonNull",
                  case let .expr(expr, _) = function.body else { return nil }
            return expr
        }.first)
        let chosen = try #require(sema.bindings.callBinding(for: appleCall)?.chosenCallee)
        let appleSignature = try #require(sema.symbols.functionSignature(for: chosen))
        let appleReceiver = try #require(appleSignature.receiverType)
        #expect(sema.types.makeNonNullable(appleReceiver) == appleReceiver)
        #expect(appleSignature.returnType == appleReceiver)
        #expect(sema.symbols.isSourceBackedSymbol(chosen))
        #expect(sema.symbols.symbol(chosen)?.flags.contains(.extensionMemberAlias) == false)
        let row = try #require(rows.first { $0.value == "Byte" })
        let parts = try rowTypes(row, index: "Long", in: ctx, sema: sema)
        let candidates = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "plus"].map(ctx.interner.intern)).filter { id in
            guard sema.symbols.externalLinkName(for: id) == "kk_cpointer_plus",
                let signature = sema.symbols.functionSignature(for: id) else { return false }
            return signature.receiverType == parts.nullable && signature.parameterTypes == [parts.argument]
                && signature.returnType == parts.nullable
        }
        #expect(candidates.count == 1)
        let fallback = try #require(candidates.first)
        #expect(sema.symbols.isSyntheticStubSymbol(fallback) || sema.symbols.isImportedStdlibSymbol(fallback))
        let file = try #require(ast.sortedFiles.first { ctx.sourceManager.path(of: $0.fileID) == path })
        let scopes = TypeCheckScopeBuilder().buildFileScopes(ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager)
        let scope = try #require(scopes[file.fileID.rawValue])
        let inference = TypeInferenceContext(ast: ast, sema: sema, resolver: OverloadResolver(), dataFlow: DataFlowAnalyzer(),
            interner: ctx.interner, scope: scope, implicitReceiverType: nil, loopDepth: 0,
            loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
            flowState: DataFlowState(), currentFileID: file.fileID, enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: ctx.interner),
            outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false,
            useUnrestrictedBuilderInference: false, useProperTypeInferenceConstraintsProcessing: false,
            globalOptInMarkerNames: [])
        #expect(scope.lookupMergingChain(ctx.interner.intern("plus")).contains(fallback))
        #expect(scope.lookupMergingChain(ctx.interner.intern("shift")).contains(fallback))
        #expect(!inference.isImportedSymbolShadowedBySource(fallback))
        for name in ["missingByteDirect", "missingByteAlias", "missingByteOperator"] {
            let function = try #require(findAllKIRFunctions(in: module).first(where: { ctx.interner.resolve($0.name) == name }))
            let calls = function.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, callee, arguments, _, canThrow, _, _, _) = instruction,
                    ctx.interner.resolve(callee) == "kk_cpointer_plus", arguments.count == 2, !canThrow else { return nil }
                return symbol
            }
            #expect(calls == [fallback], "\(imported) \(name)")
        }
    }
}
