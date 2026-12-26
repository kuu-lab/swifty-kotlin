@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeFreeablePlacementOwnershipTests {
    private static let freeCalls = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun releaseNative(scope: NativeFreeablePlacement, value: NativePtr) = scope.free(ptr = value)
        fun releasePointer(scope: NativeFreeablePlacement, value: CPointer<IntVar>?) = scope.free(ptr = value)
        fun NativeFreeablePlacement.free(ptr: String): String = ptr
        fun releaseUnrelated(scope: NativeFreeablePlacement): String = scope.free(ptr = "ordinary")
        class Unrelated { fun free(ptr: String): String = ptr }
        fun otherMember(scope: Unrelated): String = scope.free(ptr = "member")
        """

    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func exactFreeOverloadsKeepSourceArtifactOrBareOwner(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: Self.freeCalls)
        try assertFreeBindings(in: ctx) { id, _ in mode.matchesOrigin(of: id, in: ctx) }
    }

    @Test(arguments: [false, true])
    func partialInterfaceKeepsOnlyMissingOverloadSynthetic(pointerIsDeclared: Bool) throws {
        let ctx = makeCompilationContext(inputs: ["free-client.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "free-client.kt", contents: Data(Self.freeCalls.utf8))
        let annotation = "package kotlin.internal; internal annotation class KsSymbolName(val name: String)"
        _ = ctx.sourceManager.addFile(path: "free-annotation.kt", contents: Data(annotation.utf8), origin: .bundledStdlib)
        let parameter = pointerIsDeclared ? "CPointer<*>?" : "NativePtr"
        let partial = """
            @file:OptIn(ExperimentalForeignApi::class)
            package kotlinx.cinterop
            public interface NativeFreeablePlacement : NativePlacement {
                @kotlin.internal.KsSymbolName("kk_native_placement_free")
                public fun free(ptr: \(parameter)): Unit
            }
            """
        _ = ctx.sourceManager.addFile(path: "free-partial.kt", contents: Data(partial.utf8), origin: .bundledStdlib)
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        try assertFreeBindings(in: ctx) { id, pointer in
            let expectedSource = pointer == pointerIsDeclared
            return sema.symbols.isSourceBackedSymbol(id) == expectedSource
                && sema.symbols.isSyntheticStubSymbol(id) != expectedSource
        }
        let module = try #require(ctx.kir)
        let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
        let calls = dump.split(separator: "\n").filter { $0.contains("call kk_native_placement_free ") }
        #expect(calls.count == 2)
        #expect(calls.allSatisfy { $0.contains("thrown=false") })
    }

    @Test(arguments: ["distinct", "same", "other-link", "user"])
    func linkedInterfaceOverlapDoesNotHideRealCollisions(shape: String) {
        let interner = StringInterner()
        let sources = SourceManager()
        let file = sources.addFile(
            path: "interface-source.kt", contents: Data(),
            origin: shape == "user" ? .user : .bundledStdlib
        )
        let site = SourceRange(start: SourceLocation(file: file, offset: 0), end: SourceLocation(file: file, offset: 0))
        let symbols = SymbolTable()
        let types = TypeSystem()
        let ownerFQName = ["demo", "Interface"].map(interner.intern)
        let owner = symbols.define(
            kind: .interface, name: interner.intern("Interface"), fqName: ownerFQName,
            declSite: site, visibility: .public
        )
        let name = interner.intern("call")
        let fqn = ownerFQName + [name]
        let receiver = types.make(.classType(ClassType(classSymbol: owner)))
        let ordinary = symbols.define(
            kind: .function, name: name, fqName: fqn, declSite: site, visibility: .public
        )
        let fallback = symbols.define(
            kind: .function, name: name, fqName: fqn, declSite: nil, visibility: .public, flags: [.synthetic]
        )
        for id in [ordinary, fallback] { symbols.setParentSymbol(owner, for: id) }
        symbols.setFunctionSignature(
            FunctionSignature(receiverType: receiver, parameterTypes: [types.intType], returnType: types.unitType),
            for: ordinary
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiver, parameterTypes: [shape == "same" ? types.intType : types.longType],
                returnType: types.unitType
            ), for: fallback
        )
        symbols.setExternalLinkName("same_abi", for: ordinary)
        symbols.setExternalLinkName(shape == "other-link" ? "other_abi" : "same_abi", for: fallback)
        let index = BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: ownerFQName, name: name, arity: 1)])
        let diagnostics = DiagnosticEngine()
        index.warnSyntheticOverlaps(
            symbols: symbols, types: types, diagnostics: diagnostics, interner: interner, sourceManager: sources
        )
        #expect(diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }.count == (shape == "distinct" ? 0 : 1))
    }

    private func assertFreeBindings(
        in ctx: CompilationContext,
        matchesOrigin: (SymbolID, Bool) -> Bool
    ) throws {
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("'free'")
                && $0.message.contains("kotlinx.cinterop.NativeFreeablePlacement")
        })
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let ownerFQName = pkg + [ctx.interner.intern("NativeFreeablePlacement")]
        let owner = try #require(symbols.lookupNominal(fqName: ownerFQName))
        let pointer = try #require(symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("CPointer")]))
        let nativePtr = try #require(symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("NativePtr")]))
        let expectedReceiver = sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let expectedPointer = sema.types.make(.classType(ClassType(classSymbol: pointer, args: [.star], nullability: .nullable)))
        let expectedNative = sema.types.make(.classType(ClassType(classSymbol: nativePtr, args: [], nullability: .nonNull)))
        let freeName = ctx.interner.intern("free")
        let members = symbols.lookupAll(fqName: ownerFQName + [freeName])
            .filter { symbols.symbol($0)?.kind == .function }
        #expect(members.count == 2)
        let calls = memberCallExprIDs(named: "free", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4)
        let chosen = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        #expect(chosen.count == 4)
        #expect(Set(chosen.filter { symbols.parentSymbol(for: $0) == owner }) == Set(members))
        let unrelated = chosen.filter { !members.contains($0) }
        #expect(unrelated.count == 2)
        #expect(unrelated.allSatisfy { symbols.externalLinkName(for: $0) == nil && symbols.isSourceBackedSymbol($0) })
        var seen: Set<TypeID> = []
        for member in members {
            let signature = try #require(symbols.functionSignature(for: member))
            #expect(signature.receiverType == expectedReceiver)
            #expect(signature.returnType == sema.types.unitType)
            #expect(!signature.canThrow)
            #expect(signature.parameterTypes.count == 1)
            let parameter = try #require(signature.parameterTypes.first)
            seen.insert(parameter)
            #expect(signature.valueParameterSymbols.count == 1)
            let param = try #require(signature.valueParameterSymbols.first.flatMap(symbols.symbol))
            #expect(param.name == ctx.interner.intern("ptr"))
            #expect(symbols.externalLinkName(for: member) == "kk_native_placement_free")
            #expect(matchesOrigin(member, parameter == expectedPointer))
        }
        #expect(seen == [expectedPointer, expectedNative])
    }

    @Test(arguments: [false, true])
    func sourceOwnerPreservesParentAndFreeOverloads(hasBundledSource: Bool) throws {
        let path = "freeable-placement.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let caller = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        import kotlinx.cinterop.nativeHeap as aliasHeap

        fun heap(): NativeFreeablePlacement = nativeHeap
        fun heapAlias(): NativeFreeablePlacement = aliasHeap
        fun asPlacement(scope: NativeFreeablePlacement): NativePlacement = scope
        fun releaseNative(scope: NativeFreeablePlacement, value: NativePtr) = scope.free(ptr = value)
        fun releasePointer(scope: NativeFreeablePlacement, value: CPointer<IntVar>?) = scope.free(ptr = value)
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(caller.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source = try Data(contentsOf: root.appendingPathComponent(
                "Sources/CompilerCore/Stdlib/kotlinx/cinterop/NativeFreeablePlacement.kt"
            ))
            _ = ctx.sourceManager.addFile(path: "freeable-placement-bundled.kt", contents: source, origin: .bundledStdlib)
        }
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let parent = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("NativePlacement")]))
        let name = pkg + [ctx.interner.intern("NativeFreeablePlacement")]
        let interfaces = sema.symbols.lookupAll(fqName: name).filter { sema.symbols.symbol($0)?.kind == .interface }
        #expect(interfaces.count == 1)
        let placement = try #require(interfaces.first)
        #expect(sema.symbols.isSourceBackedSymbol(placement) == hasBundledSource)
        #expect(sema.types.isNominalSubtypeSymbol(placement, of: parent))
        let heapName = ctx.interner.intern("nativeHeap")
        let properties = sema.symbols.lookupAll(fqName: pkg + [heapName])
            .filter { sema.symbols.symbol($0)?.kind == .property }
        let heap = try #require(properties.count == 1 ? properties.first : nil)
        #expect(sema.symbols.isSourceBackedSymbol(heap) == hasBundledSource)
        #expect(sema.symbols.isSyntheticStubSymbol(heap) == !hasBundledSource)
        #expect(sema.symbols.propertyType(for: heap) == sema.types.make(.classType(ClassType(
            classSymbol: placement, args: [], nullability: .nonNull
        ))))
        #expect(sema.bundledIndex.contains(ownerFQName: pkg, name: heapName, arity: 0) == hasBundledSource)
        #expect(sema.symbols.externalLinkName(for: heap) == (hasBundledSource ? nil : "kk_native_heap_get"))
        let ast = try #require(ctx.ast)
        for spelling in ["nativeHeap", "aliasHeap"] {
            let expressions = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .nameRef(name, _) = ast.arena.expr(expr),
                      name == ctx.interner.intern(spelling), isUserSourceExpr(expr, in: ctx)
                else { return nil }
                return expr
            }
            let expr = try #require(expressions.count == 1 ? expressions.first : nil)
            #expect(sema.bindings.identifierSymbols[expr] == heap)
        }
        let free = ctx.interner.intern("free")
        let chosen = Set(sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.name == free ? binding.chosenCallee : nil
        })
        #expect(chosen.count == 2)
        var parameterClasses: Set<SymbolID> = []
        for callee in chosen {
            #expect(sema.symbols.parentSymbol(for: callee) == placement)
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            #expect(signature.parameterTypes.count == 1)
            let parameter = try #require(signature.parameterTypes.first)
            if case let .classType(type) = sema.types.kind(of: parameter) {
                parameterClasses.insert(type.classSymbol)
                let name = sema.symbols.symbol(type.classSymbol)?.name
                #expect(type.nullability == (name == ctx.interner.intern("CPointer") ? .nullable : .nonNull))
            } else {
                Issue.record("Expected a nominal pointer parameter")
            }
        }
        let expectedClasses = Set(["NativePtr", "CPointer"].compactMap {
            sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern($0)])
        })
        #expect(expectedClasses.count == 2)
        #expect(parameterClasses == expectedClasses)
        let module = try #require(ctx.kir)
        for caller in ["releaseNative", "releasePointer"] {
            let instructions = try findKIRFunctionBody(named: caller, in: module, interner: ctx.interner)
            #expect(instructions.contains { instruction in
                guard case let .call(callee?, _, arguments, _, _, _, _, _) = instruction else { return false }
                return chosen.contains(callee) && arguments.count == 2
            })
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func nativeHeapKeepsOneOrdinaryPropertyAndAlias(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            import kotlinx.cinterop.NativeFreeablePlacement
            import kotlinx.cinterop.nativeHeap
            import kotlinx.cinterop.nativeHeap as aliasHeap
            fun acquire(): NativeFreeablePlacement = nativeHeap
            fun acquireAlias(): NativeFreeablePlacement = aliasHeap
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let heapName = ctx.interner.intern("nativeHeap")
        let properties = sema.symbols.lookupAll(fqName: pkg + [heapName])
            .filter { sema.symbols.symbol($0)?.kind == .property }
        let heap = try #require(properties.count == 1 ? properties.first : nil)
        #expect(mode.matchesOrigin(of: heap, in: ctx))
        #expect(sema.bundledIndex.contains(ownerFQName: pkg, name: heapName, arity: 0))
        let placement = try #require(sema.symbols.lookupNominal(
            fqName: pkg + [ctx.interner.intern("NativeFreeablePlacement")]
        ))
        #expect(sema.symbols.propertyType(for: heap) == sema.types.make(.classType(ClassType(
            classSymbol: placement, args: [], nullability: .nonNull
        ))))
        for spelling in ["nativeHeap", "aliasHeap"] {
            let expressions = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .nameRef(name, _) = ast.arena.expr(expr),
                      name == ctx.interner.intern(spelling), isUserSourceExpr(expr, in: ctx)
                else { return nil }
                return expr
            }
            let expr = try #require(expressions.count == 1 ? expressions.first : nil)
            #expect(sema.bindings.identifierSymbols[expr] == heap)
        }
    }
}
