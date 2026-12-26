@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Test(arguments: [false, true])
func nativePlacementUsesSourceOrSyntheticNominal(hasSource: Bool) throws {
    let path = "placement-client.kt"
    let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
    let user = """
    @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
    import kotlinx.cinterop.CPointer
    import kotlinx.cinterop.IntVar
    import kotlinx.cinterop.NativePtr
    import kotlinx.cinterop.NativePlacement
    import kotlinx.cinterop.NativeFreeablePlacement
    fun inherited(scope: NativeFreeablePlacement): NativePlacement = scope
    fun value(scope: NativePlacement): IntVar = scope.alloc<IntVar>()
    fun array(scope: NativePlacement, n: Int): CPointer<IntVar> = scope.allocArray<IntVar>(n)
    fun raw(scope: NativePlacement, n: Long): NativePtr = scope.allocRaw(n, 4)
    """
    _ = ctx.sourceManager.addFile(path: path, contents: Data(user.utf8))
    if hasSource {
        let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
            path.deletingLastPathComponent()
        }
        let url = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlinx/cinterop/NativePlacement.kt")
        let source = try String(contentsOf: url, encoding: .utf8)
        _ = ctx.sourceManager.addFile(path: "bundled-placement.kt", contents: Data(source.utf8), origin: .bundledStdlib)
    }
    try runToKIR(ctx)
    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    let sema = try #require(ctx.sema)
    let fqn = ["kotlinx", "cinterop", "NativePlacement"].map(ctx.interner.intern)
    let owners = sema.symbols.lookupAll(fqName: fqn)
    #expect(owners.count == 1)
    let placement = try #require(owners.first.flatMap(sema.symbols.symbol))
    #expect(placement.kind == .interface)
    #expect((placement.declSite != nil) == hasSource)
    #expect(placement.flags.contains(.synthetic) == !hasSource)
    // Neither package-level name ever had a callable declaration here.
    // Keep the actual reified allocation member and its binder, not the
    // orphaned private type parameters emitted by the obsolete bootstrap.
    let pkg = Array(fqn.dropLast())
    for name in ["alloc", "place"] {
        let orphan = pkg + [ctx.interner.intern(name)]
        #expect(sema.symbols.lookupAll(fqName: orphan).isEmpty)
        #expect(sema.symbols.lookupAll(fqName: orphan + [ctx.interner.intern("T")]).isEmpty)
    }
    let allocFQName = fqn + [ctx.interner.intern("alloc")]
    let allocation = try #require(sema.symbols.lookup(fqName: allocFQName))
    let allocationSignature = try #require(sema.symbols.functionSignature(for: allocation))
    let binder = try #require(sema.symbols.lookup(fqName: allocFQName + [ctx.interner.intern("T")]))
    #expect(sema.symbols.parentSymbol(for: allocation) == placement.id)
    #expect(sema.symbols.parentSymbol(for: binder) == allocation)
    #expect(allocationSignature.typeParameterSymbols == [binder])
    #expect(allocationSignature.reifiedTypeParameterIndices == [0])
    #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == allocation })
    let freeable = try #require(sema.symbols.lookup(
        fqName: ["kotlinx", "cinterop", "NativeFreeablePlacement"].map(ctx.interner.intern)
    ))
    #expect(sema.symbols.directSupertypes(for: freeable).contains(placement.id))
    let rawName = ctx.interner.intern("allocRaw")
    let rawMethods = sema.symbols.lookupAll(fqName: fqn + [rawName])
        .filter { sema.symbols.symbol($0)?.kind == .function }
    let raw = try #require(rawMethods.count == 1 ? rawMethods.first : nil)
    #expect(sema.symbols.parentSymbol(for: raw) == placement.id)
    #expect(sema.symbols.isSourceBackedSymbol(raw) == hasSource)
    #expect(sema.symbols.isSyntheticStubSymbol(raw) == !hasSource)
    #expect(sema.bundledIndex.contains(ownerFQName: fqn, name: rawName, arity: 2) == hasSource)
    let rawSignature = try #require(sema.symbols.functionSignature(for: raw))
    #expect(rawSignature.parameterTypes == [sema.types.longType, sema.types.intType])
    #expect(rawSignature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["size", "align"])
    let pointer = try #require(sema.symbols.lookupNominal(
        fqName: ["kotlinx", "cinterop", "NativePtr"].map(ctx.interner.intern)
    ))
    #expect(rawSignature.returnType == sema.types.make(.classType(ClassType(
        classSymbol: pointer, args: [], nullability: .nonNull
    ))))
    #expect(sema.symbols.externalLinkName(for: raw) == "kk_arena_alloc_raw")
    #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == raw })
    let module = try #require(ctx.kir)
    let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
    for abi in ["kk_arena_alloc_var", "kk_arena_alloc_array", "kk_arena_alloc_raw"] {
        #expect(dump.contains("call \(abi) "), "\(abi)")
    }
}

@Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
func nativePlacementRawAllocationKeepsOrdinaryLinkedMember(mode: NativeStdlibOwnershipMode) throws {
    let ctx = try mode.context(for: """
        import kotlinx.cinterop.NativePlacement
        import kotlinx.cinterop.NativePtr
        fun raw(scope: NativePlacement): NativePtr = scope.allocRaw(size = 64L, align = 32)
        """)
    let sema = try #require(ctx.sema)
    let ast = try #require(ctx.ast)
    let ownerFQName = ["kotlinx", "cinterop", "NativePlacement"].map(ctx.interner.intern)
    let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
    let rawName = ctx.interner.intern("allocRaw")
    let candidates = sema.symbols.lookupAll(fqName: ownerFQName + [rawName])
        .filter { sema.symbols.symbol($0)?.kind == .function }
    let raw = try #require(candidates.count == 1 ? candidates.first : nil)
    #expect(sema.symbols.parentSymbol(for: raw) == owner)
    #expect(mode.matchesOrigin(of: raw, in: ctx))
    #expect(sema.symbols.externalLinkName(for: raw) == "kk_arena_alloc_raw")
    #expect(sema.bundledIndex.contains(ownerFQName: ownerFQName, name: rawName, arity: 2))
    let calls = memberCallExprIDs(named: "allocRaw", in: ast, interner: ctx.interner)
        .filter { isUserSourceExpr($0, in: ctx) }
    let call = try #require(calls.count == 1 ? calls.first : nil)
    #expect(sema.bindings.callBinding(for: call)?.chosenCallee == raw)
}
