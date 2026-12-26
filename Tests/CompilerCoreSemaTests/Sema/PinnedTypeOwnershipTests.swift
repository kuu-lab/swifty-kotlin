@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Test(arguments: [false, true])
func pinnedShapeUsesSourceOrSyntheticNominal(hasSource: Bool) throws {
    let path = "pin-client.kt"
    let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
    let user = """
    @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
    import kotlinx.cinterop.Pinned
    import kotlinx.cinterop.pin
    fun identity(handle: Pinned<String>): String = handle.get()
    fun release(handle: Pinned<ByteArray>) { handle.unpin() }
    fun create(value: String): Pinned<String> = value.pin()
    """
    _ = ctx.sourceManager.addFile(path: path, contents: Data(user.utf8))
    if hasSource {
        let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
            path.deletingLastPathComponent()
        }
        let url = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlinx/cinterop/Pinned.kt")
        let source = try String(contentsOf: url, encoding: .utf8)
        _ = ctx.sourceManager.addFile(path: "bundled-pin.kt", contents: Data(source.utf8), origin: .bundledStdlib)
    }
    try runToKIR(ctx)
    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    let sema = try #require(ctx.sema)
    let fqn = ["kotlinx", "cinterop", "Pinned"].map(ctx.interner.intern)
    let existing = sema.symbols.lookupAll(fqName: fqn)
    #expect(existing.count == 1)
    let pinned = try #require(existing.first.flatMap(sema.symbols.symbol))
    #expect((pinned.declSite != nil) == hasSource)
    #expect(pinned.flags.contains(.synthetic) == !hasSource)
    let param = try #require(sema.types.nominalTypeParameterSymbols(for: pinned.id).first)
    #expect(sema.types.nominalTypeParameterSymbols(for: pinned.id).count == 1)
    #expect(sema.symbols.typeParameterUpperBounds(for: param) == [sema.types.anyType])
    // Both lifecycle members must come from the ordinary declaration in
    // source builds, but retain their existing synthetic ABI path when bare.
    for name in ["get", "unpin"] {
        let members = sema.symbols.lookupAll(fqName: fqn + [ctx.interner.intern(name)])
            .filter { sema.symbols.symbol($0)?.kind == .function }
        #expect(members.count == 1)
        let symbol = try #require(members.first.flatMap(sema.symbols.symbol))
        #expect(symbol.flags.contains(.synthetic) == !hasSource)
        #expect((symbol.declSite != nil) == hasSource)
    }
    let packageFQName = Array(fqn.dropLast())
    let pinName = ctx.interner.intern("pin")
    let pinFunctions = sema.symbols.lookupAll(fqName: packageFQName + [pinName])
        .filter { sema.symbols.symbol($0)?.kind == .function }
    let factory = try #require(pinFunctions.count == 1 ? pinFunctions.first : nil)
    let factoryInfo = try #require(sema.symbols.symbol(factory))
    #expect((factoryInfo.declSite != nil) == hasSource)
    #expect(factoryInfo.flags.contains(.synthetic) == !hasSource)
    #expect(factoryInfo.flags.contains(.inlineFunction))
    #expect(sema.bundledIndex.containsSourceTopLevelFunctionExtension(
        ownerFQName: packageFQName + [ctx.interner.intern("T")], name: pinName, arity: 0
    ) == hasSource)
    let signature = try #require(sema.symbols.functionSignature(for: factory))
    let binder = try #require(signature.typeParameterSymbols.first)
    #expect(signature.typeParameterSymbols.count == 1)
    #expect(sema.symbols.typeParameterUpperBounds(for: binder) == [sema.types.anyType])
    let genericType = sema.types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
    #expect(signature.receiverType == genericType)
    #expect(signature.returnType == sema.types.make(.classType(ClassType(
        classSymbol: pinned.id, args: [.invariant(genericType)], nullability: .nonNull
    ))))
    #expect(signature.parameterTypes.isEmpty)
    #expect(sema.symbols.externalLinkName(for: factory) == (hasSource ? nil : "kk_pin_object"))
    let module = try #require(ctx.kir)
    let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
    for abi in ["kk_pinned_get", "kk_unpin_object", "kk_pin_object"] {
        #expect(dump.contains("call \(abi) "), "\(abi)")
    }
}

@Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
func pinFactoryKeepsOrdinaryInlineOwnership(mode: NativeStdlibOwnershipMode) throws {
    let ctx = try mode.context(for: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.Pinned
        import kotlinx.cinterop.pin
        import kotlinx.cinterop.pin as aliasPin
        fun <T : Any> retain(value: T): Pinned<T> = value.pin()
        fun retainAlias(value: ByteArray): Pinned<ByteArray> = value.aliasPin()
        """)
    let ast = try #require(ctx.ast)
    let sema = try #require(ctx.sema)
    let packageFQName = ["kotlinx", "cinterop"].map(ctx.interner.intern)
    let pinName = ctx.interner.intern("pin")
    let functions = sema.symbols.lookupAll(fqName: packageFQName + [pinName])
        .filter { sema.symbols.symbol($0)?.kind == .function }
    let factory = try #require(functions.count == 1 ? functions.first : nil)
    #expect(mode.matchesOrigin(of: factory, in: ctx))
    #expect(sema.symbols.symbol(factory)?.flags.contains(.inlineFunction) == true)
    if mode == .artifact {
        #expect(sema.bundledIndex.contains(ownerFQName: packageFQName, name: pinName, arity: 0))
    }
    for spelling in ["pin", "aliasPin"] {
        let calls = memberCallExprIDs(named: spelling, in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let call = try #require(calls.count == 1 ? calls.first : nil)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == factory)
    }
}
