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
    let module = try #require(ctx.kir)
    let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
    for abi in ["kk_pinned_get", "kk_unpin_object", "kk_pin_object"] {
        #expect(dump.contains("call \(abi) "), "\(abi)")
    }
}
